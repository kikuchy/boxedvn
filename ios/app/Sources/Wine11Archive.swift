/*
 *  BoxedVN - iOS/iPadOS port of Boxedwine
 *  Copyright (C) 2026  The BoxedWine Team
 *
 *  This program is free software; you can redistribute it and/or modify
 *  it under the terms of the GNU General Public License as published by
 *  the Free Software Foundation; either version 2 of the License, or
 *  (at your option) any later version.  See license.txt.
 */

import CryptoKit
import Foundation

/// The same pinned 32-bit runtime as scripts/fetch-rootfs.sh. Keep the
/// download pin in sync with scripts/dependencies.lock.sh (test-pins.sh).
enum Wine11Archive {
    static let url = URL(string: "https://boxedwine.org/v2/64/TinyCore15Wine11.0.zip")!
    static let size: Int64 = 216601909
    static let sha256 = "dc4a5f529a53d137205d822be110bde461e0d9ffa03e19e4bd61db621523e2ec"

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 45
        config.timeoutIntervalForResource = 1800
        return URLSession(configuration: config)
    }()

    /// URLSession writes directly to disk. Receipt and hashing are async
    /// relative to the UI; no part of the archive is loaded all at once.
    /// The caller owns the temporary file on success and must clean it up.
    static func download() async throws -> URL {
        let (file, response) = try await session.download(from: url)
        do {
            try checkResponse(response)
            try verify(file)
            return file
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }

    static func checkResponse(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse,
              http.url?.scheme == "https", http.url?.host == url.host else {
            throw DownloadError.unexpectedResponse
        }
        guard http.statusCode == 200 else {
            throw DownloadError.serverStatus(http.statusCode)
        }
    }

    static func verify(_ file: URL, size expectedSize: Int64 = size,
                       sha256 expectedHash: String = sha256) throws {
        try Task.checkCancellation()
        let values = try file.resourceValues(forKeys: [.fileSizeKey])
        guard let actualSize = values.fileSize, Int64(actualSize) == expectedSize else {
            throw DownloadError.sizeMismatch
        }

        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        var hash = SHA256()
        while let chunk = try input.read(upToCount: 1024 * 1024), !chunk.isEmpty {
            try Task.checkCancellation()
            hash.update(data: chunk)
        }
        try Task.checkCancellation()
        let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard digest == expectedHash else { throw DownloadError.checksumMismatch }
    }

    enum DownloadError: LocalizedError, Equatable {
        case unexpectedResponse, serverStatus(Int), sizeMismatch, checksumMismatch
        case setupBusy, storageUnavailable

        var errorDescription: String? {
            switch self {
            case .unexpectedResponse:
                return "Boxedwine.org returned an unexpected response."
            case .serverStatus(let code):
                return "Boxedwine.org returned HTTP \(code)."
            case .sizeMismatch:
                return "The Wine 11 download was incomplete or the wrong size."
            case .checksumMismatch:
                return "The Wine 11 download did not match the expected checksum."
            case .setupBusy:
                return "A root filesystem is already being installed."
            case .storageUnavailable:
                return "Could not access the root filesystem directory."
            }
        }
    }
}
