import Foundation

/// Files the app and widget share. The widget can't ask for Reminders access, so the app writes what it shows
/// and the widget leaves a note of what was ticked for the app to finish.
enum Todos {
    struct Item: Equatable {
        var id: String
        var title: String
    }

    // shortcut: uses a sandbox exception because locally signed builds cannot write to an app group; move to an app group if this ever gets a developer identity.
    // getpwuid because the sandbox reports the app's container as home.
    static var root = URL(fileURLWithPath: String(cString: getpwuid(getuid()).pointee.pw_dir))
        .appendingPathComponent("Library/Application Support/todo")
    static var openURL: URL { root.appendingPathComponent("open.txt") }
    static var doneURL: URL { root.appendingPathComponent("done.txt") }
    static var orderURL: URL { root.appendingPathComponent("order.txt") }

    /// Darwin notification the widget posts after a tick, so a running app finishes it right away.
    static let tickedNotification = "com.muneeb.todo.ticked"

    // MARK: open to-dos, one "id<tab>title" per line

    static func load() -> [Item] {
        lines(openURL).compactMap { line in
            let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
            return parts.count == 2 ? Item(id: parts[0], title: parts[1]) : nil
        }
    }

    static func save(_ items: [Item]) throws {
        let clean = items.compactMap { item -> String? in
            let title = item.title.components(separatedBy: .newlines).joined(separator: " ")
                .replacingOccurrences(of: "\t", with: " ").trimmingCharacters(in: .whitespaces)
            return title.isEmpty ? nil : "\(item.id)\t\(title)"
        }
        try write(clean, to: openURL)
    }

    // MARK: ticked in the widget, waiting for the app

    static func tick(_ id: String) throws {
        try write(lines(doneURL) + [id], to: doneURL)
        try save(load().filter { $0.id != id })
    }

    // shortcut: a tick landing between the read and the delete is lost; fine for one person clicking a widget.
    static func takeTicked() -> [String] {
        let ids = lines(doneURL)
        try? FileManager.default.removeItem(at: doneURL)
        return ids
    }

    // MARK: the order you dragged them into

    static func order() -> [String] { lines(orderURL) }

    static func saveOrder(_ ids: [String]) throws { try write(ids, to: orderURL) }

    /// Known ids keep their place. New ones go at the bottom, newest last.
    static func sorted<T>(_ items: [T], order: [String], id: (T) -> String, created: (T) -> Date) -> [T] {
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return items.sorted {
            switch (rank[id($0)], rank[id($1)]) {
            case let (a?, b?): return a < b
            case (nil, nil): return created($0) < created($1)
            case (nil, _): return false
            case (_, nil): return true
            }
        }
    }

    private static func lines(_ url: URL) -> [String] {
        ((try? String(contentsOf: url, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }

    private static func write(_ lines: [String], to url: URL) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
    }
}
