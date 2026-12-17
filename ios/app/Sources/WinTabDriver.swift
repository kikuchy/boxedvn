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

/// Installs BoxedVN's IA-32 driver in the writable Wine prefix. Wine searches
/// its system directory normally, so no write to the program's C: or D:
/// directory (or its potentially stale shortcut path) is needed.
enum WinTabDriver {
    private static let filename = "wintab32.dll"
    private static let systemDirectory = ["home", "username", ".wine", "drive_c",
                                          "windows", "system32"]

    /// Returns the override value, or nil if this prefix/app does not use
    /// the bundled driver. Never replace a different DLL supplied by a user.
    static func prepare(enabled: Bool, bundledDLL: URL?, prefix: URL,
                        applicationFolder: URL) throws -> String? {
        guard let source = bundledDLL,
              (try? source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
            if enabled { throw SetupError.notBundled }
            return nil
        }
        let manager = FileManager.default
        let sidecar = applicationFolder.appendingPathComponent(filename)
        let target = systemDirectory.reduce(prefix) {
            $0.appendingPathComponent($1, isDirectory: true)
        }.appendingPathComponent(filename)

        func matchesBundle(_ file: URL) -> Bool {
            (try? manager.destinationOfSymbolicLink(atPath: file.path)) == nil &&
                manager.contentsEqual(atPath: file.path, andPath: source.path)
        }
        func exists(_ file: URL) -> Bool {
            manager.fileExists(atPath: file.path) ||
                (try? manager.destinationOfSymbolicLink(atPath: file.path)) != nil
        }
        if !enabled {
            return matchesBundle(target) || matchesBundle(sidecar) ? "b" : nil
        }

        // App-local DLLs outrank system32 in Wine's search order. Do not
        // silently load someone else's native driver when tablet mode is on.
        if exists(sidecar) && !matchesBundle(sidecar) {
            throw SetupError.conflictingDriver("next to the Windows program")
        }

        // Check the root and each existing parent rather than following a
        // symbolic link out of a writable prefix.
        var directory = prefix
        for component in [""] + systemDirectory {
            if !component.isEmpty {
                directory = directory.appendingPathComponent(component, isDirectory: true)
            }
            if (try? manager.destinationOfSymbolicLink(atPath: directory.path)) != nil {
                throw SetupError.linkedDirectory
            }
            do {
                try manager.createDirectory(at: directory, withIntermediateDirectories: true)
            } catch {
                throw SetupError.installFailed(error.localizedDescription)
            }
        }

        if exists(target) {
            guard matchesBundle(target) else {
                throw SetupError.conflictingDriver("in the Wine prefix's system32 folder")
            }
        } else {
            do {
                try manager.copyItem(at: source, to: target)
            } catch {
                throw SetupError.installFailed(error.localizedDescription)
            }
        }
        return "n"
    }

    enum SetupError: LocalizedError {
        case notBundled, conflictingDriver(String), linkedDirectory, installFailed(String)

        var errorDescription: String? {
            switch self {
            case .notBundled:
                return "This BoxedVN build does not contain the WinTab driver. "
                     + "Build and install it with --require-tablet."
            case .conflictingDriver(let location):
                return "BoxedVN found a different wintab32.dll \(location). "
                     + "It was not overwritten."
            case .linkedDirectory:
                return "BoxedVN cannot install WinTab through a linked prefix directory."
            case .installFailed(let reason):
                return "Could not install BoxedVN's WinTab driver in Wine's system32 folder: "
                     + reason
            }
        }
    }
}
