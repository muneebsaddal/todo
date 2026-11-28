// Run with ./check.sh
import Foundation

typealias Item = Todos.Item
Todos.root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

assert(Todos.load() == [], "missing file reads as empty")
try Todos.save([Item(id: "1", title: "buy milk"), Item(id: "2", title: "call\nmom\tnow"), Item(id: "3", title: "  ")])
assert(Todos.load() == [Item(id: "1", title: "buy milk"), Item(id: "2", title: "call mom now")], "one clean line each, blanks dropped")

// Ticking in the widget hides it at once and queues it for the app, once.
try Todos.tick("1")
assert(Todos.load() == [Item(id: "2", title: "call mom now")], "ticked item leaves the widget")
try Todos.tick("2")
assert(Todos.takeTicked() == ["1", "2"], "app gets every tick")
assert(Todos.takeTicked() == [], "and only once")

// Dragged order wins, new ones go at the bottom.
let old = Date.distantPast, new = Date.now
let items = [("a", old), ("b", old), ("c", new), ("d", old)]
let order = { (o: [String]) in Todos.sorted(items, order: o, id: { $0.0 }, created: { $0.1 }).map { $0.0 } }
assert(order(["b", "a"]) == ["b", "a", "d", "c"], "saved order, then unknown at the bottom newest last")
try Todos.saveOrder(["d", "c", "b", "a"])
assert(order(Todos.order()) == ["d", "c", "b", "a"], "order survives a save")
print("ok")
