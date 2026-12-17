/*
 * BoxedVN - iOS/iPadOS port of Boxedwine
 * Copyright (C) 2026 The BoxedWine Team. GPLv2 or later; see license.txt.
 */
import Foundation

@main
struct ShortcutStorageTests {
    static func main() throws {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        let old = "/CoreSimulator/Devices/DEADBEEF/data/Containers/Data/Application/23D352EA-101A-4F11-A207-88757A3FFD20"
        let current = temp.appendingPathComponent("Documents/Containers", isDirectory: true)
        let relocated = current.appendingPathComponent("2/Files", isDirectory: true)
        let executable = relocated.appendingPathComponent("SAI/sai2.exe")
        try FileManager.default.createDirectory(
            at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([0x4d, 0x5a]).write(to: executable)

        // Legacy manifest had a shortcut ID in its prefix field. D: lookup
        // uses no prefix metadata; the old UUID never becomes the launch path.
        let legacy = old + "/Documents/Containers/2/Files"
        let resolved = ShortcutStoragePath.containerFilesDirectory(storedPath: legacy, base: current)
        precondition(resolved?.path == relocated.path)
        precondition(FileManager.default.fileExists(atPath: resolved!.appendingPathComponent("SAI/sai2.exe").path))

        let portable = ShortcutStoragePath.portableContainerFilesPath(for: relocated, base: current)
        precondition(portable == "../../Containers/2/Files")
        precondition(ShortcutStoragePath.containerFilesDirectory(
            storedPath: portable!, base: current)?.path == relocated.path)
        precondition(ShortcutStoragePath.containerFilesDirectory(
            storedPath: legacy + "/", base: current)?.path == relocated.path)

        for nonlocal in [
            "/backup/Documents/Containers/2/Files",
            old + "/Documents/Containers/../Files",
            old + "/Documents/Containers/2/Files/subdir",
            "/../../Containers/2/Files",
            "../../../Containers/2/Files",
            old + "/Documents/Containers/2/Files/../Files"
        ] {
            precondition(ShortcutStoragePath.containerFilesDirectory(
                storedPath: nonlocal, base: current) == nil, nonlocal)
        }

        let missing = ShortcutStoragePath.containerFilesDirectory(
            storedPath: old + "/Documents/Containers/7/Files", base: current)!
        precondition(missing.path == current.appendingPathComponent("7/Files").path)
        precondition(!FileManager.default.fileExists(atPath: missing.path))

        precondition(ShortcutStoragePath.installedDriveCPrefix(
            storedPath: old + "/Library/Application Support/prefixes/container-2/home/username/.wine/drive_c"
        ) == "container-2")
        precondition(ShortcutStoragePath.installedDriveCPrefix(
            storedPath: "/external/prefixes/unrelated/home/username/.wine/drive_c"
        ) == nil)
        print("Shortcut storage paths passed")
    }
}
