import Foundation
import Network

/// App assets only. The server never has a reference to the user's selected folder.
final class StaticServer {
    let token = UUID().uuidString
    private let root: URL
    private let queue = DispatchQueue(label: "bvn.static")
    private let listener: NWListener
    private var clients: [UUID: NWConnection] = [:]
    private let allowed: [String: String] = [
        "st-jit/player.html": "text/html; charset=utf-8", "st-jit/native.js": "text/javascript",
        "st-jit/filename.js": "text/javascript", "st-jit/fullscreen.css": "text/css", "st-jit/boxedwine-shell.js": "text/javascript",
        "st-jit/boxedwine.js": "text/javascript", "st-jit/boxedwine.css": "text/css",
        "st-jit/fsfs.js": "text/javascript", "touch.js": "text/javascript",
        "st-jit/boxedwine.wasm": "application/wasm", "data/pilot-wine11.zip": "application/zip",
        "data/sai-trial.zip": "application/zip", "data/viewport.zip": "application/zip"
    ]

    init(root: URL) throws {
        self.root = root
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: params)
    }

    func start(_ ready: @escaping (Result<URL, Error>) -> Void) {
        listener.stateUpdateHandler = { [weak self] state in
            guard let self = self else { return }
            switch state {
            case .ready:
                guard let port = self.listener.port, let base = URL(string: "http://127.0.0.1:\(port.rawValue)/\(self.token)/") else { return }
                DispatchQueue.main.async { ready(.success(base)) }
            case .failed(let error):
                DispatchQueue.main.async { ready(.failure(error)) }
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            guard let self = self, self.clients.count < 12 else { connection.cancel(); return }
            let id = UUID()
            self.clients[id] = connection
            connection.start(queue: self.queue)
            self.receive(connection, id, Data())
            self.queue.asyncAfter(deadline: .now() + 90) { [weak self] in self?.finish(id) }
        }
        listener.start(queue: queue)
    }

    deinit { listener.cancel() }
    private func finish(_ id: UUID) { clients.removeValue(forKey: id)?.cancel() }

    private func receive(_ c: NWConnection, _ id: UUID, _ previous: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, ended, error in
            guard let self = self else { return }
            var bytes = previous
            if let data = data { bytes.append(data) }
            guard bytes.count <= 16_384, error == nil else { self.finish(id); return }
            if let range = bytes.range(of: Data([13,10,13,10])) {
                self.respond(c, id, String(decoding: bytes[..<range.lowerBound], as: UTF8.self))
            } else if ended { self.finish(id) } else { self.receive(c, id, bytes) }
        }
    }

    private func respond(_ c: NWConnection, _ id: UUID, _ request: String) {
        let parts = request.components(separatedBy: "\r\n").first?.split(separator: " ") ?? []
        let prefix = "/\(token)/"
        let path = parts.count == 3 ? String(parts[1].split(separator: "?", maxSplits: 1).first ?? "") : ""
        guard parts.count == 3, ["GET", "HEAD"].contains(String(parts[0])), path.hasPrefix(prefix),
              let type = allowed[String(path.dropFirst(prefix.count))],
              let handle = try? FileHandle(forReadingFrom: root.appendingPathComponent(String(path.dropFirst(prefix.count)))),
              let size = try? handle.seekToEnd(), (try? handle.seek(toOffset: 0)) != nil else {
            c.send(content: Data("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8), completion: .contentProcessed { [weak self] _ in self?.finish(id) })
            return
        }
        let header = "HTTP/1.1 200 OK\r\nContent-Type: \(type)\r\nContent-Length: \(size)\r\nConnection: close\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\n\r\n"
        c.send(content: Data(header.utf8), completion: .contentProcessed { [weak self] error in
            if error != nil || parts[0] == "HEAD" { try? handle.close(); self?.finish(id) }
            else { self?.send(c, id, handle) }
        })
    }

    private func send(_ c: NWConnection, _ id: UUID, _ file: FileHandle) {
        guard let block = try? file.read(upToCount: 256*1024), !block.isEmpty else {
            try? file.close(); finish(id); return
        }
        c.send(content: block, completion: .contentProcessed { [weak self] error in
            if error != nil { try? file.close(); self?.finish(id) } else { self?.send(c, id, file) }
        })
    }
}
