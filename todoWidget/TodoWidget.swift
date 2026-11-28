import AppIntents
import SwiftUI
import WidgetKit

/// Clicking a circle in the widget. The app finishes it in Reminders, since only the app has access.
struct TickIntent: AppIntent {
    static var title: LocalizedStringResource = "Done"

    @Parameter(title: "To-do") var id: String

    init() {}
    init(id: String) { self.id = id }

    func perform() async throws -> some IntentResult {
        try Todos.tick(id)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName(Todos.tickedNotification as CFString), nil, nil, true)
        return .result()
    }
}

struct TodoEntry: TimelineEntry {
    var date = Date.now
    var items: [Todos.Item]
}

struct TodoProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodoEntry { TodoEntry(items: []) }

    func getSnapshot(in context: Context, completion: @escaping (TodoEntry) -> Void) {
        completion(TodoEntry(items: Todos.load()))
    }

    // The app asks for a reload, so no schedule is needed.
    func getTimeline(in context: Context, completion: @escaping (Timeline<TodoEntry>) -> Void) {
        completion(Timeline(entries: [TodoEntry(items: Todos.load())], policy: .never))
    }
}

struct TodoWidgetView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetFamily) private var family
    let entry: TodoEntry

    private var ink: Color { scheme == .dark ? .white : .black }
    private var room: Int { family == .systemLarge ? 11 : 4 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if entry.items.isEmpty {
                Text("Nothing to do").foregroundStyle(.secondary)
            }
            ForEach(entry.items.prefix(room), id: \.id) { item in
                HStack(spacing: 8) {
                    Button(intent: TickIntent(id: item.id)) {
                        Image(systemName: "circle").font(.system(size: 15, weight: .light)).foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    Text(item.title).lineLimit(1)
                }
            }
            if entry.items.count > room {
                Text("+\(entry.items.count - room) more").foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 14))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(ink)
        .containerBackground(scheme == .dark ? Color.black : .white, for: .widget)
    }
}

@main
struct TodoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Todo", provider: TodoProvider()) {
            TodoWidgetView(entry: $0)
        }
        .configurationDisplayName("todo")
        .description("Your open to-dos.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
