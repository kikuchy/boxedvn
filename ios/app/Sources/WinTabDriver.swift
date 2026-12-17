/*
 *  BoxedVN - iOS/iPadOS port of Boxedwine
 *  Copyright (C) 2026  The BoxedWine Team
 *
 *  This program is free software; you can redistribute it and/or modify
 *  it under the terms of the GNU General Public License as published by
 *  the Free Software Foundation; either version 2 of the License, or
 *  (at your option) any later version.  See license.txt.
 */

import Foundation

/// Stages the bundled IA-32 WinTab DLL in the Wine prefix. Wine can pick an
/// app-local driver first, so an unrecognized file must be left alone unless
/// the user explicitly asks to preserve it under a separate backup name.
enum WinTabDriver {
    private static let filename = "wintab32.dll"
    private static let systemDirectory = ["home", "username", ".wine", "drive_c",
                                          "windows", "system32"]

    struct Conflict: Equatable {
        let url: URL
        let location: String
        fileprivate let size: UInt64?
        fileprivate let inode: UInt64?
        fileprivate let device: UInt64?
        fileprivate let modified: Date?
    }

    struct Preparation {
        let loadOrder: String
        let backups: [URL]
    }

    static func prepare(enabled: Bool, bundledDLL: URL?, prefix: URL,
                        applicationFolder: URL, applicationRoot: URL? = nil,
                        approvedBackups: [Conflict] = [],
                        copy: (URL, URL) throws -> Void = { try FileManager.default.copyItem(at: $0, to: $1) }
    ) throws -> Preparation? {
        let manager = FileManager.default

        func attributes(_ path: URL) -> [FileAttributeKey: Any]? {
            try? manager.attributesOfItem(atPath: path.path)
        }
        func matchesBundle(_ file: URL, _ source: URL) -> Bool {
            guard let metadata = attributes(file),
                  metadata[.type] as? FileAttributeType == .typeRegular else { return false }
            if manager.contentsEqual(atPath: file.path, andPath: source.path) { return true }
            // Local rebuilds can differ solely in the PE timestamp/checksum.
            // Compare all remaining bytes, not just exported names/strings.
            guard let size = metadata[.size] as? NSNumber, size.uint64Value <= 8 * 1024 * 1024,
                  size == attributes(source)?[.size] as? NSNumber,
                  let a = try? Data(contentsOf: file), let b = try? Data(contentsOf: source),
                  let normalized = normalizedUnsignedPE32(a) else { return false }
            return normalized == normalizedUnsignedPE32(b)
        }
        guard let source = bundledDLL,
              attributes(source)?[.type] as? FileAttributeType == .typeRegular else {
            if enabled { throw SetupError.notBundled }
            return nil
        }

        let base = prefix.standardizedFileURL
        var system = base
        var prefixDirectories = [base]
        for component in systemDirectory {
            system = system.appendingPathComponent(component, isDirectory: true)
            prefixDirectories.append(system)
        }
        let app = applicationFolder.standardizedFileURL
        let appMetadata = attributes(app)
        let systemMetadata = attributes(system)
        let sameDirectory = app.path == system.path || (
            appMetadata?[.type] as? FileAttributeType == .typeDirectory &&
            systemMetadata?[.type] as? FileAttributeType == .typeDirectory &&
            (appMetadata?[.systemNumber] as? NSNumber) != nil &&
            (appMetadata?[.systemNumber] as? NSNumber) == (systemMetadata?[.systemNumber] as? NSNumber) &&
            (appMetadata?[.systemFileNumber] as? NSNumber) != nil &&
            (appMetadata?[.systemFileNumber] as? NSNumber) == (systemMetadata?[.systemFileNumber] as? NSNumber))
        let folders: [(URL, String)] = (sameDirectory ? [] : [
            (app, "next to the Windows program")
        ]) + [(system, "in the Wine prefix's system32 folder")]

        // The Windows loader also sees case variants on a case-sensitive
        // volume. A backup name deliberately never matches this filter.
        func candidates(in directory: URL) throws -> [URL] {
            guard manager.fileExists(atPath: directory.path) else { return [] }
            return try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                .filter { $0.lastPathComponent.caseInsensitiveCompare(filename) == .orderedSame }
                .sorted { $0.path < $1.path }
        }

        if !enabled {
            for (directory, _) in folders {
                if let files = try? candidates(in: directory),
                   files.contains(where: { matchesBundle($0, source) }) {
                    return Preparation(loadOrder: "b", backups: [])
                }
            }
            return nil
        }

        if prefixDirectories.contains(where: {
            attributes($0)?[.type] as? FileAttributeType == .typeSymbolicLink
        }) {
            throw SetupError.linkedDirectory
        }
        // Check the imported content folder and each component of the
        // executable's directory. Do not inspect OS aliases above that root.
        var appDirectory = (applicationRoot ?? app).standardizedFileURL
        let rootComponents = appDirectory.pathComponents
        guard app.pathComponents.starts(with: rootComponents) else {
            throw SetupError.outsideApplicationRoot
        }
        let components = app.pathComponents.dropFirst(rootComponents.count)
        for component in [""] + Array(components) {
            if !component.isEmpty {
                appDirectory = appDirectory.appendingPathComponent(component, isDirectory: true)
            }
            if attributes(appDirectory)?[.type] as? FileAttributeType == .typeSymbolicLink {
                throw SetupError.linkedDirectory
            }
        }

        func snapshot(_ file: URL, _ location: String) throws -> Conflict {
            guard let metadata = attributes(file),
                  metadata[.type] as? FileAttributeType == .typeRegular else {
                throw SetupError.unmovableDriver(file.lastPathComponent, location)
            }
            return Conflict(url: file, location: location,
                size: (metadata[.size] as? NSNumber)?.uint64Value,
                inode: (metadata[.systemFileNumber] as? NSNumber)?.uint64Value,
                device: (metadata[.systemNumber] as? NSNumber)?.uint64Value,
                modified: metadata[.modificationDate] as? Date)
        }
        var conflicts: [Conflict] = []
        for (directory, location) in folders {
            for file in try candidates(in: directory) where !matchesBundle(file, source) {
                conflicts.append(try snapshot(file, location))
            }
        }
        if !conflicts.isEmpty && conflicts != approvedBackups {
            throw SetupError.conflictingDrivers(conflicts)
        }

        let target = system.appendingPathComponent(filename)
        var moved: [(Conflict, URL)] = []
        // Stage beside the target, then commit with a non-replacing move.
        // A partial copy never occupies the real Wine DLL name.
        let staged = system.appendingPathComponent(".boxedvn-wintab-" + UUID().uuidString)
        var stagedCopyAttempted = false
        defer {
            if stagedCopyAttempted { try? manager.removeItem(at: staged) }
        }
        do {
            try manager.createDirectory(at: system, withIntermediateDirectories: true)
            for conflict in conflicts {
                guard try snapshot(conflict.url, conflict.location) == conflict else {
                    throw SetupError.filesChanged
                }
                let backup = conflict.url.deletingLastPathComponent().appendingPathComponent(
                    conflict.url.lastPathComponent + ".boxedvn-backup-" + UUID().uuidString)
                try manager.moveItem(at: conflict.url, to: backup)
                moved.append((conflict, backup))
            }

            for (directory, _) in folders {
                guard try candidates(in: directory).allSatisfy({ matchesBundle($0, source) }) else {
                    throw SetupError.filesChanged
                }
            }
            if try candidates(in: system).isEmpty {
                guard attributes(staged) == nil else { throw SetupError.filesChanged }
                stagedCopyAttempted = true
                try copy(source, staged)
                try manager.moveItem(at: staged, to: target)
                stagedCopyAttempted = false
            }
        } catch {
            var held: [String] = []
            for (conflict, backup) in moved.reversed() {
                do {
                    // moveItem refuses to overwrite a new file at the old path.
                    try manager.moveItem(at: backup, to: conflict.url)
                } catch {
                    held.append(backup.lastPathComponent + " " + conflict.location)
                }
            }
            let retained = held.isEmpty ? "" : " Originals remain in: " + held.joined(separator: ", ")
            throw SetupError.installFailed(error.localizedDescription + retained)
        }
        return Preparation(loadOrder: "n", backups: moved.map { $0.1 })
    }

    /// Accept only a real unsigned Win32 DLL. Ignore two non-code metadata
    /// fields which can change between otherwise byte-identical builds.
    private static func normalizedUnsignedPE32(_ file: Data) -> Data? {
        func read(_ offset: Int, _ count: Int) -> Int {
            (0..<count).reduce(0) { $0 | (Int(file[offset + $1]) << ($1 * 8)) }
        }
        guard file.count >= 64, read(0, 2) == 0x5a4d else { return nil }
        let pe = read(0x3c, 4)
        guard pe >= 64, pe <= file.count - 24,
              read(pe, 4) == 0x00004550, read(pe + 4, 2) == 0x014c,
              read(pe + 22, 2) & 0x2000 != 0 else { return nil }
        let optional = pe + 24
        let optionalSize = read(pe + 20, 2)
        guard optionalSize >= 136, optional <= file.count - optionalSize,
              read(optional, 2) == 0x010b, read(optional + 92, 4) >= 5,
              read(optional + 128, 4) == 0, read(optional + 132, 4) == 0 else { return nil }
        var normalized = file
        normalized.resetBytes(in: (pe + 8)..<(pe + 12))
        normalized.resetBytes(in: (optional + 64)..<(optional + 68))
        return normalized
    }

    enum SetupError: LocalizedError {
        case notBundled, conflictingDrivers([Conflict]), linkedDirectory, filesChanged, outsideApplicationRoot
        case unmovableDriver(String, String), installFailed(String)

        var errorDescription: String? {
            switch self {
            case .notBundled:
                return "This BoxedVN build does not contain the WinTab driver. "
                     + "Build and install it with --require-tablet."
            case .conflictingDrivers(let conflicts):
                let locations = conflicts.map { "• " + $0.url.lastPathComponent + " " + $0.location }
                return "BoxedVN found a different WinTab driver:\n" + locations.joined(separator: "\n")
                     + "\n\nBack Up and Launch keeps each original in its folder under a unique "
                     + ".boxedvn-backup name, then starts the program with BoxedVN's driver. "
                     + "Cancel leaves the files unchanged."
            case .linkedDirectory:
                return "BoxedVN cannot install or back up WinTab through a linked folder."
            case .outsideApplicationRoot:
                return "The selected program folder is outside its imported content directory."
            case .filesChanged:
                return "A WinTab file changed while preparing the launch. Try again."
            case .unmovableDriver(let name, let location):
                return "BoxedVN could not safely back up " + name + " " + location
                     + ". It was left unchanged."
            case .installFailed(let reason):
                return "Could not install BoxedVN's WinTab driver: " + reason
            }
        }
    }
}
