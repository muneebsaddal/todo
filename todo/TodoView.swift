import EventKit
import SwiftUI
import WidgetKit

/// Your Apple Reminders as a plain list. Due dates are left alone, never set.
@MainActor
final class TodoModel: ObservableObject {
    let store = EKEventStore()
    @Published var items: [EKReminder] = []
    @Published var finishing: Set<String> = []
    @Published var error: String?
    private var order = Todos.order()

    init() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.load() }
        }
        NotificationCenter.default.addObserver(forName: .widgetTicked, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.finishWidgetTicks() }
        }
        Task {
            do {
                if try await store.requestFullAccessToReminders() { finishWidgetTicks() } else { error = "Allow todo in System Settings > Privacy > Reminders" }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    func load() {
        let open = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        store.fetchReminders(matching: open) { found in
            Task { @MainActor in
                withAnimation(.easeOut(duration: 0.2)) {
                    self.items = Todos.sorted(found ?? [], order: self.order,
                                              id: \.calendarItemIdentifier, created: { $0.creationDate ?? .distantPast })
                }
                self.share()
            }
        }
    }

    func add(_ title: String) {
        let r = EKReminder(eventStore: store)
        r.title = title
        r.calendar = store.defaultCalendarForNewReminders()
        commit { try store.save(r, commit: true) }
    }

    func rename(_ r: EKReminder, to title: String) {
        guard title != r.title else { return }
        r.title = title
        commit { try store.save(r, commit: true) }
    }

    /// Ticked items stay a moment, so a second click takes it back.
    func tick(_ r: EKReminder, undo: UndoManager?) {
        let id = r.calendarItemIdentifier
        if finishing.remove(id) != nil { return }
        finishing.insert(id)
        Task {
            try? await Task.sleep(for: .seconds(1))
            guard finishing.remove(id) != nil else { return }
            setDone(r, true)
            undo?.registerUndo(withTarget: self) { $0.setDone(r, false) }
            undo?.setActionName("Done")
        }
    }

    func setDone(_ r: EKReminder, _ isDone: Bool) {
        r.isCompleted = isDone
        commit { try store.save(r, commit: true) }
    }

    /// Uses the Reminders priority, so it shows there too. Order stays as is.
    func toggleUrgent(_ r: EKReminder) {
        r.priority = r.isUrgent ? 0 : 1
        commit { try store.save(r, commit: true) }
    }

    func delete(_ r: EKReminder) {
        commit { try store.remove(r, commit: true) }
    }

    func move(from: IndexSet, to: Int) {
        items.move(fromOffsets: from, toOffset: to)
        order = items.map(\.calendarItemIdentifier)
        try? Todos.saveOrder(order)
        share()
    }

    private func finishWidgetTicks() {
        // Without access the ticks can't be finished, so leave them queued.
        guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else { return }
        for id in Todos.takeTicked() {
            if let r = store.calendarItem(withIdentifier: id) as? EKReminder { r.isCompleted = true; try? store.save(r, commit: false) }
        }
        commit { try store.commit() }
    }

    /// What the widget shows.
    private func share() {
        try? Todos.save(items.map { Todos.Item(id: $0.calendarItemIdentifier, title: $0.title ?? "") })
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func commit(_ change: () throws -> Void) {
        do {
            try change()
            error = nil
        } catch {
            self.error = "Not saved: \(error.localizedDescription)"
        }
        load()
    }
}

extension EKReminder {
    // Reminders counts 1-4 as high priority.
    var isUrgent: Bool { (1...4).contains(priority) }
}

extension Notification.Name {
    static let widgetTicked = Notification.Name(Todos.tickedNotification)
}

struct TodoView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.undoManager) private var undo
    @StateObject private var model = TodoModel()
    @State private var draft = ""
    @FocusState private var focused: Bool

    private var ink: Color { scheme == .dark ? .white : .black }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            List {
                ForEach(model.items, id: \.calendarItemIdentifier) { r in
                    TodoRow(reminder: r, finishing: model.finishing.contains(r.calendarItemIdentifier), model: model,
                            tick: { model.tick(r, undo: undo) })
                }
                .onMove(perform: model.move)
            }
            .scrollContentBackground(.hidden)
            .defaultScrollAnchor(.bottom)
            .padding(.horizontal, 4)
            .padding(.top, 28)

            Divider().padding(.horizontal, 20)

            TextField("Add", text: $draft)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .focused($focused)
                .onSubmit {
                    let title = draft.trimmingCharacters(in: .whitespaces)
                    if !title.isEmpty { model.add(title) }
                    draft = ""
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 20)

            if let error = model.error {
                Text(error)
                    .font(.system(size: 13))
                    .foregroundStyle(.red)
                    .padding(16)
            }
        }
        .foregroundStyle(ink)
        .tint(ink)
        .frame(minWidth: 280, minHeight: 180)
        .onAppear { focused = true }
        .onExitCommand { NSApp.hide(nil) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            focused = true
            NotificationCenter.default.post(name: .widgetTicked, object: nil)
        }
    }
}

struct TodoRow: View {
    let reminder: EKReminder
    let finishing: Bool
    let model: TodoModel
    let tick: () -> Void
    @State private var title: String
    @State private var editing = false

    init(reminder: EKReminder, finishing: Bool, model: TodoModel, tick: @escaping () -> Void) {
        self.reminder = reminder
        self.finishing = finishing
        self.model = model
        self.tick = tick
        _title = State(initialValue: reminder.title ?? "")
    }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: tick) {
                Image(systemName: finishing ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16, weight: .light))
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(finishing ? .primary : .secondary)
            }
            .buttonStyle(.plain)
            .help(finishing ? "Undo" : "Done")

            // Plain text so the row can be dragged. Click to edit.
            if editing {
                EditField(text: $title, save: save, cancel: { title = reminder.title ?? ""; editing = false })
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            } else {
                HStack(spacing: 6) {
                    Text(title)
                        .strikethrough(finishing)
                        .foregroundStyle(finishing ? .secondary : .primary)
                    if reminder.isUrgent {
                        Image(systemName: "exclamationmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.red)
                            .help("Urgent")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { editing = true }
            }
        }
        .font(.system(size: 14))
        .padding(.vertical, 4)
        .animation(.easeOut(duration: 0.2), value: finishing)
        .contextMenu {
            Button("Edit") { editing = true }
            Button(reminder.isUrgent ? "Not urgent" : "Urgent") { model.toggleUrgent(reminder) }
            Button("Delete", role: .destructive) { model.delete(reminder) }
        }
    }

    private func save() {
        editing = false
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { title = reminder.title ?? "" } else { model.rename(reminder, to: trimmed) }
    }
}

/// SwiftUI's TextField greys the row and selects all text while editing. This shows only the cursor.
struct EditField: NSViewRepresentable {
    @Binding var text: String
    let save: () -> Void
    let cancel: () -> Void

    func makeNSView(context: Context) -> NSTextField {
        let f = NSTextField(string: text)
        f.isBordered = false
        f.drawsBackground = false
        f.focusRingType = .none
        f.font = .systemFont(ofSize: 14)
        // Same pure ink as the row text.
        f.textColor = NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .white : .black }
        f.delegate = context.coordinator
        DispatchQueue.main.async {
            f.window?.makeFirstResponder(f)
            guard let editor = f.currentEditor() as? NSTextView else { return }
            editor.selectedRange = NSRange(location: (f.stringValue as NSString).length, length: 0)
            editor.drawsBackground = false
            editor.insertionPointColor = .labelColor
        }
        return f
    }

    func updateNSView(_ f: NSTextField, context: Context) { context.coordinator.parent = self }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: EditField
        private var cancelled = false
        init(_ parent: EditField) { self.parent = parent }

        func controlTextDidChange(_ n: Notification) {
            parent.text = (n.object as? NSTextField)?.stringValue ?? parent.text
        }

        // Enter or clicking away saves; Escape cancels instead of hiding the app.
        func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
            guard sel == #selector(NSResponder.cancelOperation(_:)) else { return false }
            cancelled = true
            parent.cancel()
            return true
        }

        func controlTextDidEndEditing(_ n: Notification) {
            if !cancelled { parent.save() }
        }
    }
}
