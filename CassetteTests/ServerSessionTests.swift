// Moozig — based on Cassette, music client for Subsonic/OpenSubsonic servers
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import AudioStreaming
import Foundation
import Network
import Testing
@testable import Cassette

/// Сервер на один ответ: отдаёт `reply` и запоминает заголовок запроса.
private final class OneShotServer: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "one-shot-server")
    private(set) var request = ""
    /// Проходит, когда пришёл первый запрос.
    let (arrivals, arrived) = AsyncStream.makeStream(of: Void.self)
    var port: UInt16 { listener.port?.rawValue ?? 0 }

    init(reply: String) async throws {
        listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { [weak self, queue] connection in
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, _, _ in
                self?.request = String(decoding: data ?? Data(), as: UTF8.self)
                self?.arrived.yield()
                connection.send(content: Data(reply.utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        await withCheckedContinuation { (ready: CheckedContinuation<Void, Never>) in
            listener.stateUpdateHandler = { state in
                if case .ready = state { ready.resume() }
            }
            listener.start(queue: queue)
        }
    }

    deinit { listener.cancel() }
}

@Suite("Server session")
struct ServerSessionTests {
    @Test("a redirect to another origin does not carry the proxy headers")
    func redirectDropsHeaders() async throws {
        let stranger = try await OneShotServer(reply: "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok")
        let server = try await OneShotServer(
            reply: "HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:\(stranger.port)/x\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
        var request = URLRequest(url: try #require(URL(string: "http://127.0.0.1:\(server.port)/rest/stream")))
        request.setValue("proxy-secret", forHTTPHeaderField: "CF-Access-Client-Secret")
        request.setValue("bytes=0-", forHTTPHeaderField: "Range")

        let (data, _) = try await ServerSession.make(.ephemeral).data(for: request)

        #expect(String(decoding: data, as: UTF8.self) == "ok")
        #expect(server.request.contains("proxy-secret"))
        #expect(stranger.request.contains("GET /x"))
        #expect(!stranger.request.contains("proxy-secret"))
        #expect(stranger.request.contains("bytes=0-"))
    }

    @MainActor
    @Test("the player's own network layer drops them too", .timeLimit(.minutes(1)))
    func playerRedirectDropsHeaders() async throws {
        let stranger = try await OneShotServer(reply: "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok")
        let server = try await OneShotServer(
            reply: "HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:\(stranger.port)/x\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
        let player = AudioPlayer()
        player.play(url: try #require(URL(string: "http://127.0.0.1:\(server.port)/rest/stream")),
                    headers: ["CF-Access-Client-Secret": "proxy-secret"])

        for await _ in stranger.arrivals { break }
        player.stop()

        #expect(server.request.contains("proxy-secret"))
        #expect(stranger.request.contains("GET /x"))
        #expect(!stranger.request.contains("proxy-secret"))
    }

    @Test("headers survive the same origin and the upgrade to https", arguments: [
        ("https://a.example/x", true), ("https://A.example:443/x", true),
        ("https://b.example/x", false), ("http://a.example/x", false), ("https://a.example:8443/x", false),
    ])
    func originRules(target: String, isKept: Bool) throws {
        var request = URLRequest(url: try #require(URL(string: target)))
        request.setValue("s", forHTTPHeaderField: "X-Proxy")
        let cleaned = RedirectHeaderGuard.cleaned(request, from: URL(string: "https://a.example/rest"))
        #expect((cleaned.value(forHTTPHeaderField: "X-Proxy") == "s") == isKept)
        request.url = URL(string: "https://a.example/x")
        #expect(RedirectHeaderGuard.cleaned(request, from: URL(string: "http://a.example:4533/rest"))
            .value(forHTTPHeaderField: "X-Proxy") == "s")
    }

    @Test("requests with the login in the address are not cached on disk")
    func noURLCache() {
        #expect(ServerSession.make().configuration.urlCache == nil)
    }

    @Test("a plus in the query reaches the server as a plus")
    func plusIsEscaped() throws {
        let url = try #require(URL(string: "https://a.example/rest/ping?u=a+b@c.d&q=AC%20DC"))
        #expect(url.escapingPlus.absoluteString == "https://a.example/rest/ping?u=a%2Bb@c.d&q=AC%20DC")
        let plain = try #require(URL(string: "https://a.example/a+b"))
        #expect(plain.escapingPlus == plain)
    }

    @Test("a foreign id cannot leave its folder", arguments: [
        ("al-1_65@thumb", "al-1_65@thumb"), ("../../Library/x", ".._.._Library_x"), ("..", "_.."), ("", "_"),
    ])
    func safeFileName(id: String, name: String) {
        #expect(id.safeFileName == name)
        let folder = URL(fileURLWithPath: "/tmp/covers", isDirectory: true)
        #expect(folder.appendingPathComponent(id.safeFileName).standardized.deletingLastPathComponent().path == "/tmp/covers")
    }

    @Test("downloads stay out of the backup")
    func excludedFromBackup() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        DownloadService.excludeFromBackup(folder)
        #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }
}
