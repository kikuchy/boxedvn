import Foundation

struct AppProfile: Codable {
    var tablet = false
    var gestures = false
    var network = false
    var shareFiles = false
    // Optional so older saved/imported profiles keep all their settings.
    var matchIPadDisplay: Bool?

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
    func prepare(_ game: Game, writableRoot: URL,
                 approvedWinTabBackups: [WinTabDriver.Conflict] = []) throws -> [String] {
        var env = GameLibrary.environment(for: game)
        let source = Bundle.main.url(forResource: "wintab32", withExtension: "dll")
        guard let winTab = try WinTabDriver.prepare(
            enabled: tablet, bundledDLL: source, prefix: writableRoot,
            applicationFolder: game.compatibilityDirectory,
            applicationRoot: game.contentDirectory,
            approvedBackups: approvedWinTabBackups) else { return env }
        for backup in winTab.backups {
            Log.write("Preserved WinTab driver: \(backup.path)", category: "tablet")
        }
        if tablet {
            Log.write("WinTab driver available in C:/windows/system32.",
                      category: "tablet")
        }
        let key = "WINEDLLOVERRIDES="
        let overrides = env.filter { $0.hasPrefix(key) }
            .flatMap { $0.dropFirst(key.count).split(separator: ";").map(String.init) }
            .filter { !$0.lowercased().hasPrefix("wintab32=") }
        env.removeAll { $0.hasPrefix(key) }
        env.append(key + (overrides + ["wintab32=\(winTab.loadOrder)"]).joined(separator: ";"))
        return env
    }
}
