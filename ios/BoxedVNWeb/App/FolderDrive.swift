import Foundation

final class FolderDrive {
    static let chunk = 256 * 1024
    static let fileLimit = 192 * 1024 * 1024
    private let defaults = UserDefaults.standard
    private let key = "driveDBookmark"
    private var root: URL?
    private var scoped = false
    private struct Write {
        var path: [String]
        var url: URL
        var offset: Int
    }
    private var writes: [String: Write] = [:]

    enum Problem: LocalizedError {
        case invalid, noFolder, missing, limit, changed, folderNotEmpty
        var errorDescription: String? {
            switch self {
            case .invalid: return "Invalid D: path or operation"
            case .noFolder: return "No accessible folder is assigned to D:"
            case .missing: return "File not found"
            case .limit: return "D: trial limit exceeded (192 MB per file)"
            case .changed: return "The selected item changed or is a symbolic link"
            case .folderNotEmpty: return "Won't delete a nonempty folder"
            }
        }
    }

    deinit { release() }
    var name: String? { root?.lastPathComponent }
    func restore() {
        guard let bookmark = defaults.data(forKey: key) else { return }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale) else { return }
        try? select(url)
    }

    func select(_ url: URL) throws {
        let acquired = url.startAccessingSecurityScopedResource()
        do {
            guard try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else { throw Problem.invalid }
            _ = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
            release()
            root = url
            scoped = acquired
            if let bookmark = try? url.bookmarkData(options: [.minimalBookmark], includingResourceValuesForKeys: nil, relativeTo: nil) {
                defaults.set(bookmark, forKey: key)
            } else { defaults.removeObject(forKey: key) }
        } catch {
            if acquired { url.stopAccessingSecurityScopedResource() }
            throw error
        }
    }

    func forget() { release(); defaults.removeObject(forKey: key) }

    private func release() {
        for write in writes.values { try? FileManager.default.removeItem(at: write.url) }
        writes.removeAll()
        if scoped { root?.stopAccessingSecurityScopedResource() }
        scoped = false
        root = nil
    }

    private func resolve(_ path: [String], missingLeaf: Bool = false) throws -> URL {
        guard let root = root else { throw Problem.noFolder }
        guard path.count <= 32 else { throw Problem.invalid }
        var url = root
        for (index, part) in path.enumerated() {
            guard !part.isEmpty, part != ".", part != "..", part.utf8.count <= 255,
                  !part.contains("/"), !part.contains("\\"), !part.contains("\0") else { throw Problem.invalid }
            url.appendPathComponent(part)
            do {
                let v = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey])
                guard v.isSymbolicLink != true, v.isDirectory == true || (index == path.count-1 && v.isRegularFile == true) else { throw Problem.changed }
            } catch let error as NSError where missingLeaf && index == path.count-1 && error.domain == NSCocoaErrorDomain && [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(error.code) {}
        }
        return url
    }

    private func coordinated(_ url: URL, write: Bool = false, replacing: Bool = false, _ perform: @escaping (URL) throws -> Any) throws -> Any {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var error: NSError?
        var outcome: Result<Any, Error>?
        let body = { (coordinatedURL: URL) in
            outcome = Result { try perform(coordinatedURL) }
        }
        if write { coordinator.coordinate(writingItemAt: url, options: replacing ? .forReplacing : [], error: &error) { body($0) } }
        else { coordinator.coordinate(readingItemAt: url, options: [], error: &error) { body($0) } }
        if let error = error { throw error }
        return try outcome?.get() ?? NSNull()
    }

    private func metadata(_ url: URL) throws -> [String: Any] {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey, .fileSizeKey])
        return ["name": url.lastPathComponent, "kind": values.isDirectory == true ? "directory" : "file",
                "size": values.fileSize ?? 0, "lastModified": (values.contentModificationDate?.timeIntervalSince1970 ?? 0)*1000]
    }

    func handle(_ request: [String: Any]) throws -> Any {
        guard let op = request["op"] as? String, let path = request["path"] as? [String] else { throw Problem.invalid }
        let manager = FileManager.default
        if op == "abort" || op == "chunk" || op == "finish" {
            guard let id = request["id"] as? String, var stage = writes[id], stage.path == path else { throw Problem.invalid }
            if op == "abort" {
                writes.removeValue(forKey: id); try? manager.removeItem(at: stage.url); return NSNull()
            }
            if op == "chunk" {
                guard let text = request["bytes"] as? String, text.count <= 350_000, let data = Data(base64Encoded: text),
                      data.count <= Self.chunk, stage.offset + data.count <= Self.fileLimit,
                      request["offset"] as? Int == stage.offset else { throw Problem.limit }
                let out = try FileHandle(forWritingTo: stage.url)
                defer { try? out.close() }
                try out.seek(toOffset: UInt64(stage.offset))
                try out.write(contentsOf: data)
                stage.offset += data.count
                writes[id] = stage
                return NSNull()
            }
            defer { writes.removeValue(forKey: id); try? manager.removeItem(at: stage.url) }
            guard stage.offset == request["size"] as? Int else { throw Problem.invalid }
            let url = try resolve(path, missingLeaf: true)
            return try coordinated(url, write: true, replacing: true) { destination in
                _ = try self.resolve(path, missingLeaf: true)
                let data = try Data(contentsOf: stage.url, options: .mappedIfSafe)
                try data.write(to: destination, options: .atomic)
                return try self.metadata(destination)
            }
        }
        let url = try resolve(path, missingLeaf: op == "mkdir" || op == "begin")
        if op != "list" && path.isEmpty { throw Problem.invalid }
        switch op {
        case "list":
            return try coordinated(url) { folder in
                let keys: [URLResourceKey] = [.isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
                let items = try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
                guard items.count <= 250 else { throw Problem.limit }
                return try items.compactMap { item -> [String: Any]? in
                    let type = try item.resourceValues(forKeys: Set(keys))
                    guard type.isSymbolicLink != true, type.isDirectory == true || type.isRegularFile == true else { return nil }
                    return try self.metadata(item)
                }
            }
        case "stat": return try metadata(url)
        case "read":
            guard let offset = request["offset"] as? Int, let count = request["count"] as? Int,
                  (0...Self.fileLimit).contains(offset), (0...Self.chunk).contains(count) else { throw Problem.limit }
            return try coordinated(url) { file in
                _ = try self.resolve(path)
                let fd = try FileHandle(forReadingFrom: file)
                defer { try? fd.close() }
                try fd.seek(toOffset: UInt64(offset))
                return try (fd.read(upToCount: count) ?? Data()).base64EncodedString()
            }
        case "mkdir":
            return try coordinated(url, write: true) { directory in
                if !manager.fileExists(atPath: directory.path) { try manager.createDirectory(at: directory, withIntermediateDirectories: false) }
                guard try directory.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else { throw Problem.invalid }
                return self.name ?? ""
            }
        case "begin":
            guard writes.count < 4 else { throw Problem.limit }
            let id = UUID().uuidString
            let temp = manager.temporaryDirectory.appendingPathComponent("boxedvn-write-" + id)
            guard manager.createFile(atPath: temp.path, contents: nil) else { throw Problem.invalid }
            writes[id] = Write(path: path, url: temp, offset: 0)
            return id
        case "remove":
            return try coordinated(url, write: true) { item in
                _ = try self.resolve(path)
                if try item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true,
                   try !manager.contentsOfDirectory(atPath: item.path).isEmpty { throw Problem.folderNotEmpty }
                try manager.removeItem(at: item)
                return NSNull()
            }
        default: throw Problem.invalid
        }
    }
}
