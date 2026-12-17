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
        let app = root.appendingPathComponent("No longer mounted/SAI")
        let target = prefix.appendingPathComponent("home/username/.wine/drive_c/windows/system32/wintab32.dll")
        let sidecar = app.appendingPathComponent("WinTab32.DLL")

        // Unsigned, bounded PE32 header for identity tests. The byte at 500 is
        // synthetic content: changing it must not count as a metadata rebuild.
        func pe(_ timestamp: UInt8, _ payload: UInt8, signed: Bool = false) -> Data {
            var data = Data(repeating: 0, count: 512)
            data[0] = 0x4d; data[1] = 0x5a; data[0x3c] = 64
            data[64] = 0x50; data[65] = 0x45
            data[68] = 0x4c; data[69] = 0x01
            data[72] = timestamp; data[84] = 224; data[87] = 0x20
            data[88] = 0x0b; data[89] = 0x01
            data[152] = timestamp; data[180] = 16
            if signed { data[216] = 0x01 }
            data[500] = payload
            return data
        }
        let bytes = pe(1, 0x30)
        let sameBuild = pe(2, 0x30)
        let userDLL = pe(1, 0xff)
        let signedDLL = pe(2, 0x30, signed: true)
        try bytes.write(to: bundle)

        func prepare(_ enabled: Bool, source: URL? = nil, approve: [WinTabDriver.Conflict] = [])
            throws -> WinTabDriver.Preparation {
            try WinTabDriver.prepare(enabled: enabled, bundledDLL: source ?? bundle, prefix: prefix,
                                     applicationFolder: app, approvedBackups: approve)
        }
        func conflicts() throws -> [WinTabDriver.Conflict] {
            do {
                _ = try prepare(true)
                preconditionFailure("Expected a conflict, but preparation accepted the DLL.")
            } catch WinTabDriver.SetupError.conflictingDrivers(let files) {
                return files
            }
        }
        func expect(_ url: URL, equals expected: Data) throws {
            let actual = try Data(contentsOf: url)
            precondition(actual == expected, "Unexpected contents at \(url.lastPathComponent)")
        }

        let initial = try prepare(false)
        precondition(initial.loadOrder == "b" && initial.backups.isEmpty && !manager.fileExists(atPath: prefix.path))
        let enabled = try prepare(true)
        try expect(target, equals: bytes)
        precondition(enabled.loadOrder == "n" && enabled.backups.isEmpty == true)
        precondition(!manager.fileExists(atPath: app.path))
        let repeated = try prepare(true)
        let disabled = try prepare(false)
        precondition(repeated.loadOrder == "n" && disabled.loadOrder == "b")

        try manager.createDirectory(at: app, withIntermediateDirectories: true)
        try sameBuild.write(to: sidecar)
        try sameBuild.write(to: target)
        let equivalent = try prepare(true)
        precondition(equivalent.loadOrder == "n" && equivalent.backups.isEmpty == true)
        try expect(sidecar, equals: sameBuild)
        try expect(target, equals: sameBuild)

        // A change in actual bytes or a signature never gets reclassified as
        // an equivalent build. No sidecar or prefix DLL is moved before consent.
        try userDLL.write(to: sidecar)
        try signedDLL.write(to: target)
        // Turning the option off never falls back to the unknown native DLL
        // on disk, even when this build has no bundled driver to compare.
        let disabledWithConflict = try WinTabDriver.prepare(
            enabled: false, bundledDLL: nil, prefix: prefix, applicationFolder: app)
        precondition(disabledWithConflict.loadOrder == "b" && disabledWithConflict.backups.isEmpty)
        try expect(sidecar, equals: userDLL)
        try expect(target, equals: signedDLL)

        let original = try conflicts()
        precondition(original.map { $0.url.lastPathComponent } == ["WinTab32.DLL", "wintab32.dll"])
        try expect(sidecar, equals: userDLL)
        try expect(target, equals: signedDLL)

        let replacement = pe(6, 0xbe)
        try replacement.write(to: sidecar, options: .atomic)
        do {
            _ = try prepare(true, approve: original)
            preconditionFailure("Approved a file that changed after the prompt.")
        } catch WinTabDriver.SetupError.conflictingDrivers {}
        try expect(sidecar, equals: replacement)
        try expect(target, equals: signedDLL)

        let approved = try conflicts()
        // Make the copy fail after both original DLLs were moved. The old
        // filenames and every original byte must be restored.
        enum FixtureError: Error { case copy }
        do {
            _ = try WinTabDriver.prepare(enabled: true, bundledDLL: bundle, prefix: prefix,
                                         applicationFolder: app, approvedBackups: approved) {
                _, staged in
                try Data([0xff]).write(to: staged)
                throw FixtureError.copy
            }
            preconditionFailure("Treated partial staging as success.")
        } catch WinTabDriver.SetupError.installFailed {}
        try expect(sidecar, equals: replacement)
        try expect(target, equals: signedDLL)
        let prefixFiles = try manager.contentsOfDirectory(atPath: target.deletingLastPathComponent().path)
        precondition(prefixFiles == ["wintab32.dll"])
        let appFiles = try manager.contentsOfDirectory(atPath: app.path)
        precondition(appFiles == ["WinTab32.DLL"])

        let afterRollback = try conflicts()
        let prepared = try prepare(true, approve: afterRollback)
        precondition(prepared.loadOrder == "n" && prepared.backups.count == 2)
        let backups = prepared.backups
        try expect(backups[0], equals: replacement)
        try expect(backups[1], equals: signedDLL)
        try expect(target, equals: bytes)
        precondition(!manager.fileExists(atPath: sidecar.path))
        precondition(backups[0].deletingLastPathComponent().path == app.path)
        let preparedAgain = try prepare(true)
        precondition(preparedAgain.backups.isEmpty == true)
        try expect(backups[0], equals: replacement)
        try expect(backups[1], equals: signedDLL)

        try manager.createSymbolicLink(at: sidecar, withDestinationURL: backups[0])
        do {
            _ = try prepare(true)
            preconditionFailure("Allowed moving a symlink.")
        } catch WinTabDriver.SetupError.unmovableDriver {}
        let link = try manager.destinationOfSymbolicLink(atPath: sidecar.path)
        precondition(link == backups[0].path)
        try manager.removeItem(at: sidecar)

        let importedRoot = root.appendingPathComponent("Imported Game", isDirectory: true)
        try manager.createDirectory(at: importedRoot, withIntermediateDirectories: true)
        let linkedSubdirectory = importedRoot.appendingPathComponent("linked")
        try manager.createSymbolicLink(at: linkedSubdirectory, withDestinationURL: app.deletingLastPathComponent())
        let stagedOutside = linkedSubdirectory.appendingPathComponent("SAI")
        do {
            _ = try WinTabDriver.prepare(enabled: true, bundledDLL: bundle, prefix: prefix,
                                         applicationFolder: stagedOutside, applicationRoot: importedRoot)
            preconditionFailure("Followed a linked intermediate app folder.")
        } catch WinTabDriver.SetupError.linkedDirectory {}
        do {
            _ = try WinTabDriver.prepare(enabled: true, bundledDLL: bundle, prefix: prefix,
                                         applicationFolder: app, applicationRoot: importedRoot)
            preconditionFailure("Accepted an application folder outside the imported root.")
        } catch WinTabDriver.SetupError.outsideApplicationRoot {}

        let missingSource = root.appendingPathComponent("missing.dll")
        do {
            _ = try prepare(true, source: missingSource)
            preconditionFailure("Accepted a missing bundle resource.")
        } catch WinTabDriver.SetupError.notBundled {}
        try manager.removeItem(at: prefix)
        try manager.createSymbolicLink(at: prefix, withDestinationURL: app)
        do {
            _ = try prepare(true)
            preconditionFailure("Followed a symlink out of the prefix.")
        } catch WinTabDriver.SetupError.linkedDirectory {}
        print("WinTab driver staging checks passed.")
    }
}
