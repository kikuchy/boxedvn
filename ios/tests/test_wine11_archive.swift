/*
 *  BoxedVN - iOS/iPadOS port of Boxedwine
 *  Copyright (C) 2026 The BoxedWine Team. GPLv2 or later; see license.txt.
 */
import Foundation

@main
struct Wine11ArchiveTest {
    struct ExpectedFailure: Error {}

    static func checkFailure(_ check: () throws -> Void,
                             expecting: (Error) -> Bool) throws {
        do {
            try check()
            throw ExpectedFailure()
        } catch {
            guard expecting(error) else { throw error }
        }
    }

    static func main() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let file = directory.appendingPathComponent("download")
        let contents = Data("abc".utf8)
        let hash = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        try contents.write(to: file)
        try Wine11Archive.verify(file, size: 3, sha256: hash)
        try checkFailure({
            try Wine11Archive.verify(file, size: 4, sha256: hash)
        }, expecting: {
            ($0 as? Wine11Archive.DownloadError) == .sizeMismatch
        })
        try Data("xyz".utf8).write(to: file)
        try checkFailure({
            try Wine11Archive.verify(file, size: 3, sha256: hash)
        }, expecting: {
            ($0 as? Wine11Archive.DownloadError) == .checksumMismatch
        })

        func response(_ url: URL, status: Int) -> HTTPURLResponse {
            HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                            headerFields: nil)!
        }
        try Wine11Archive.checkResponse(response(Wine11Archive.url, status: 200))
        try checkFailure({
            try Wine11Archive.checkResponse(response(Wine11Archive.url, status: 206))
        }, expecting: {
            ($0 as? Wine11Archive.DownloadError) == .serverStatus(206)
        })
        try checkFailure({
            let other = URL(string: "https://example.invalid/root.zip")!
            try Wine11Archive.checkResponse(response(other, status: 200))
        }, expecting: {
            ($0 as? Wine11Archive.DownloadError) == .unexpectedResponse
        })

        try await Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            try checkFailure({
                try Wine11Archive.verify(file, size: 3, sha256: hash)
            }, expecting: { $0 is CancellationError })
        }.value

        if CommandLine.arguments.count == 2 {
            if CommandLine.arguments[1] == "--download" {
                let downloaded = try await Wine11Archive.download()
                defer { try? FileManager.default.removeItem(at: downloaded) }
                print("Live pinned download verified.")
            } else {
                try Wine11Archive.verify(URL(fileURLWithPath: CommandLine.arguments[1]))
            }
        }
        print("Wine 11 archive checks passed.")
    }
}
