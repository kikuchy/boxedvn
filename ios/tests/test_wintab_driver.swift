/*
 *  BoxedVN - iOS/iPadOS port of Boxedwine
 *  Copyright (C) 2026 The BoxedWine Team. GPLv2 or later; see license.txt.
 */
import Foundation

@main
struct WinTabDriverTest {
    static func main() throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }

        let bundle = root.appendingPathComponent("wintab32.dll")
        let prefix = root.appendingPathComponent("Empty prefix")
        let oldAppFolder = root.appendingPathComponent("No longer mounted/SAI")
        let target = prefix.appendingPathComponent("home/username/.wine/drive_c/windows/system32/wintab32.dll")
        let bytes = Data([0x4d, 0x5a, 0x30])
        try bytes.write(to: bundle)

        func prepare(_ enabled: Bool, source: URL? = nil) throws -> String? {
            try WinTabDriver.prepare(enabled: enabled, bundledDLL: source ?? bundle,
                                     prefix: prefix, applicationFolder: oldAppFolder)
        }
        let initial = try prepare(false)
        precondition(initial == nil && !manager.fileExists(atPath: prefix.path))
        let enabled = try prepare(true)
        let installed = try Data(contentsOf: target)
        precondition(enabled == "n" && installed == bytes)
        precondition(!manager.fileExists(atPath: oldAppFolder.path))
        let repeated = try prepare(true)
        let disabled = try prepare(false)
        precondition(repeated == "n" && disabled == "b")

        let userDLL = Data([0x4d, 0x5a, 0xff])
        try userDLL.write(to: target)
        do {
            _ = try prepare(true)
            preconditionFailure("Replaced a user DLL.")
        } catch WinTabDriver.SetupError.conflictingDriver {}
        let preserved = try Data(contentsOf: target)
        precondition(preserved == userDLL)
        try manager.removeItem(at: target)

        try manager.createDirectory(at: oldAppFolder, withIntermediateDirectories: true)
        let sidecar = oldAppFolder.appendingPathComponent("wintab32.dll")
        try userDLL.write(to: sidecar)
        do {
            _ = try prepare(true)
            preconditionFailure("Ignored a conflicting DLL beside the program.")
        } catch WinTabDriver.SetupError.conflictingDriver {}
        let sidecarPreserved = try Data(contentsOf: sidecar)
        precondition(sidecarPreserved == userDLL && !manager.fileExists(atPath: target.path))

        try bytes.write(to: sidecar)
        let legacyDisabled = try prepare(false)
        precondition(legacyDisabled == "b")
        let legacyEnabled = try prepare(true)
        precondition(legacyEnabled == "n")
        let missingSource = root.appendingPathComponent("missing.dll")
        do {
            _ = try prepare(true, source: missingSource)
            preconditionFailure("Accepted a missing bundle resource.")
        } catch WinTabDriver.SetupError.notBundled {}

        try manager.removeItem(at: prefix)
        try manager.createSymbolicLink(at: prefix, withDestinationURL: oldAppFolder)
        do {
            _ = try prepare(true)
            preconditionFailure("Followed a symlink out of the prefix.")
        } catch WinTabDriver.SetupError.linkedDirectory {}
        print("WinTab driver staging checks passed.")
    }
}
