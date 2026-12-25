import Foundation
let fm = FileManager.default
let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
try fm.createDirectory(at: root, withIntermediateDirectories: false)
defer { try? fm.removeItem(at: root) }
let suite = "net.kikuchy.boxedvn.drive-test-" + UUID().uuidString
let prefs = UserDefaults(suiteName: suite)!
defer { prefs.removePersistentDomain(forName: suite) }
let drive = FolderDrive(defaults: prefs)
try drive.select(root)
defer { drive.forget() }
let file = root.appendingPathComponent("テスト.sai2")
let old = Data(repeating: 65, count: 2 * FolderDrive.chunk)
let other = Data(repeating: 66, count: old.count)
func put(_ bytes: Data) throws {
    var e: NSError?
    var result: Result<Void, Error>?
    NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: file, options: .forReplacing, error: &e) { url in
        result = Result { try bytes.write(to: url, options: .atomic) }
    }
    if let e { throw e }
    guard let result else { fatalError("no accessor") }
    try result.get()
}
func call(_ op: String, _ fields: [String: Any] = [:]) throws -> Any {
    try drive.handle(fields.merging(["op": op, "path": ["テスト.sai2"]]) { _, b in b })
}
func revision() throws -> String {
    (try call("stat") as! [String: Any])["revision"] as! String
}
func expectConflict(_ operation: () throws -> Void) throws {
    do {
        try operation()
        fatalError("Unexpected success despite destination change")
    } catch FolderDrive.Problem.changed {}
}
func stage(_ bytes: Data, expected: String, beforeFinish: () throws -> Void = {}) throws {
    let id = try call("begin", ["expected": expected]) as! String
    for offset in stride(from: 0, to: bytes.count, by: FolderDrive.chunk) {
        let part = bytes[offset..<min(offset + FolderDrive.chunk, bytes.count)]
        _ = try call("chunk", ["id": id, "offset": offset, "bytes": part.base64EncodedString()])
    }
    try beforeFinish()
    _ = try call("finish", ["id": id, "size": bytes.count])
}
try put(old)
let initial = try revision()
try expectConflict { try stage(old, expected: initial) { try put(other) } }
let retained = try Data(contentsOf: file)
precondition(retained == other)
try expectConflict { _ = try call("begin", ["expected": initial]) }

try fm.removeItem(at: file)
try expectConflict { try stage(old, expected: "missing") { try put(other) } }
let stillRetained = try Data(contentsOf: file)
precondition(stillRetained == other)

let forRead = try revision()
let fields: [String: Any] = ["expected": forRead, "count": FolderDrive.chunk]
let first = try call("read", fields.merging(["offset": 0]) { _, b in b }) as! String
precondition(Data(base64Encoded: first)?.first == 66)
try put(old)
try expectConflict {
    _ = try call("read", fields.merging(["offset": FolderDrive.chunk]) { _, b in b })
}
let forWrite = try revision()
try stage(other, expected: forWrite)
let overwritten = try Data(contentsOf: file)
precondition(overwritten == other)
try fm.removeItem(at: file)
try stage(old, expected: "missing")
let created = try Data(contentsOf: file)
precondition(created == old)
print("D: Swift regression passed: stale begin, concurrent overwrite/create, mixed read, normal save")
