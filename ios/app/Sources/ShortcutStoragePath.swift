/*
 *  BoxedVN - iOS/iPadOS port of Boxedwine
 *  Copyright (C) 2026  The BoxedWine Team
 *  GPLv2 or later; see license.txt.
 */

import Foundation

/// Recognizes only app-owned paths. A manifest is not a promise that an
/// absolute iOS data-container path will survive an install or restore.
enum ShortcutStoragePath {
    private static let driveCSuffix = ["home", "username", ".wine", "drive_c"]

    static func portableContainerFilesPath(for directory: URL, base: URL) -> String? {
        let normalized = directory.standardizedFileURL
        let parent = normalized.deletingLastPathComponent()
        guard normalized.lastPathComponent == "Files",
              parent.deletingLastPathComponent().path == base.standardizedFileURL.path,
              isIdentifier(parent.lastPathComponent) else { return nil }
        return "../../Containers/\(parent.lastPathComponent)/Files"
    }

    static func containerFilesDirectory(storedPath: String, base: URL) -> URL? {
        let normalized = storedPath.replacingOccurrences(of: "\\", with: "/")
        let parts = normalized.split(separator: "/").map(String.init)
        guard parts.count >= 5, parts[parts.count - 3] == "Containers",
              parts.last == "Files", isIdentifier(parts[parts.count - 2]) else { return nil }
        let parent = Array(parts.dropLast(3))
        let owned = normalized.hasPrefix("/")
            ? isAppDataDirectory(parent, ending: ["Documents"])
            : parent == ["..", ".."]
        guard owned else { return nil }
        return base.appendingPathComponent(parts[parts.count - 2], isDirectory: true)
            .appendingPathComponent("Files", isDirectory: true)
    }

    /// Very old bridge builds wrote the shortcut ID rather than the requested
    /// prefix. C: must use the prefix that actually owns the installed EXE.
    static func installedDriveCPrefix(storedPath: String) -> String? {
        let normalized = storedPath.replacingOccurrences(of: "\\", with: "/")
        let parts = normalized.split(separator: "/").map(String.init)
        guard normalized.hasPrefix("/"), parts.count > driveCSuffix.count,
              Array(parts.suffix(driveCSuffix.count)) == driveCSuffix else { return nil }
        let prefix = parts[parts.count - driveCSuffix.count - 1]
        guard isIdentifier(prefix),
              isAppDataDirectory(Array(parts.dropLast(driveCSuffix.count + 1)),
                                 ending: ["Library", "Application Support", "prefixes"])
              else { return nil }
        return prefix
    }

    private static func isAppDataDirectory(_ parts: [String], ending: [String]) -> Bool {
        guard parts.count >= 4 + ending.count,
              !parts.contains("."), !parts.contains(".."),
              Array(parts.suffix(ending.count)) == ending else { return false }
        let app = Array(parts.dropLast(ending.count).suffix(4))
        return Array(app.prefix(3)) == ["Containers", "Data", "Application"] &&
            UUID(uuidString: app[3]) != nil
    }

    private static func isIdentifier(_ id: String) -> Bool {
        !id.isEmpty && id.utf8.count <= 64 &&
            id.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
    }
}
