import Foundation

struct AppProfile: Codable {
    var tablet = false
    var gestures = false
    var network = false
    var shareFiles = false

    static let drawing = AppProfile(tablet: true, gestures: true)

    var json: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard let data = try? encoder.encode(self) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    func save(_ id: String) {
        UserDefaults.standard.set(json, forKey: "BoxedWin.profile." + id)
    }

    static func load(_ id: String) -> Self {
        let json = UserDefaults.standard.string(forKey: "BoxedWin.profile." + id) ?? ""
        return (try? JSONDecoder().decode(Self.self, from: Data(json.utf8))) ?? Self()
    }

    @MainActor
    func prepare(_ game: Game) throws -> [String] {
        var env = GameLibrary.environment(for: game)
        let root = game.contentDirectory.standardizedFileURL.resolvingSymlinksInPath()
        let folder = root.appendingPathComponent(game.selectedExecutable)
            .deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
        guard folder.path == root.path || folder.path.hasPrefix(root.path + "/") else {
            throw CocoaError(.fileWriteNoPermission)
        }
        let dll = folder.appendingPathComponent("wintab32.dll")
        guard let source = Bundle.main.url(forResource: "wintab32", withExtension: "dll") else {
            if tablet { throw NSError(domain: "BoxedWin", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Build the tablet DLL with scripts/build-tablet.sh before packaging."
            ]) }
            return env
        }
        let manager = FileManager.default
        let installed = manager.fileExists(atPath: dll.path)
        if !tablet && !installed { return env }
        if installed {
            guard dll.resolvingSymlinksInPath().path == dll.path,
                  manager.contentsEqual(atPath: source.path, andPath: dll.path) else {
                if tablet { throw CocoaError(.fileWriteFileExists) }
                return env
            }
        } else {
            try manager.copyItem(at: source, to: dll)
        }
        let key = "WINEDLLOVERRIDES="
        let overrides = env.filter { $0.hasPrefix(key) }
            .flatMap { $0.dropFirst(key.count).split(separator: ";").map(String.init) }
            .filter { !$0.lowercased().hasPrefix("wintab32=") }
        env.removeAll { $0.hasPrefix(key) }
        env.append(key + (overrides + [tablet ? "wintab32=n" : "wintab32=b"]).joined(separator: ";"))
        return env
    }
}
