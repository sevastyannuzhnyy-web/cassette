import CryptoKit
import Foundation
import SwiftSonic
import Testing
@testable import Cassette

// MARK: - Shared fixtures (WaveModelTests uses them too)

/// Транспорт-заглушка: пишет запросы, отвечает обработчиком.
nonisolated final class WaveStubTransport: WaveTransport, @unchecked Sendable {
    struct Reply: Sendable {
        var status = 200
        var body = Data()
        var headers: [String: String] = [:]
        /// Куда увёл редирект; nil — ответил сам запрошенный адрес.
        var url: URL?
    }

    private let lock = NSLock()
    private var recorded: [URLRequest] = []
    private var handler: @Sendable (URLRequest) async throws -> Reply

    init(_ handler: @escaping @Sendable (URLRequest) async throws -> Reply = { _ in Reply(status: 404) }) {
        self.handler = handler
    }

    var requests: [URLRequest] { lock.withLock { recorded } }

    func setHandler(_ handler: @escaping @Sendable (URLRequest) async throws -> Reply) {
        lock.withLock { self.handler = handler }
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let handler = lock.withLock {
            recorded.append(request)
            return self.handler
        }
        let reply = try await handler(request)
        let response = HTTPURLResponse(url: reply.url ?? request.url!, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: reply.headers)!
        return (reply.body, response)
    }
}

@MainActor
enum WaveAPIFixtures {
    nonisolated static let endpoint = WaveEndpoint(
        baseURL: URL(string: "https://wave.test:8443/nav/wave/api/v1")!,
        authQuery: [
            URLQueryItem(name: "u", value: "seva"),
            URLQueryItem(name: "t", value: "tok"),
            URLQueryItem(name: "s", value: "salt"),
            URLQueryItem(name: "v", value: "1.16.1"),
            URLQueryItem(name: "c", value: "Cassette"),
        ],
        headers: ["X-Proxy-Token": "secret"]
    )

    static func track(_ id: String, duration: Int = 200) -> WaveTrack {
        WaveTrack(
            id: id, title: "Title \(id)", artist: "Artist", album: "Album", albumId: "al-\(id)",
            coverArt: nil, duration: duration, x: 0.5, y: 0.5, energySource: .audiomuse, isNew: false, why: ""
        )
    }

    static func state(_ ids: [String], x: Double = 0.55, y: Double = 0.5, answer: String? = nil) -> WaveState {
        WaveState(
            course: WaveCourse(x: x, y: y, label: "как обычно"),
            isDefault: y == 0.5,
            queue: ids.map { track($0) },
            history: [],
            answer: answer,
            answerTrackIds: []
        )
    }

    static let map = WaveMap(
        albums: [WaveMapAlbum(albumId: "al-1", coverArt: "al-1", artist: "A", album: "B", x: 0.1, y: 0.2, trackCount: 3)],
        bounds: WaveBounds(minX: 0, maxX: 0.95, minY: 0, maxY: 1)
    )

    static func json<T: Encodable>(_ value: T) -> Data { try! JSONEncoder().encode(value) }

    static func ok<T: Encodable>(_ value: T, headers: [String: String] = [:]) -> WaveStubTransport.Reply {
        WaveStubTransport.Reply(status: 200, body: json(value), headers: headers)
    }

    nonisolated static func tempDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("wave-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    nonisolated static func bodyJSON(_ request: URLRequest) -> [String: String] {
        guard let data = request.httpBody,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return object.mapValues { "\($0)" }
    }

    nonisolated static func query(_ request: URLRequest) -> [String: String] {
        let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
    }
}

// MARK: - Tests

@Suite("Wave client")
@MainActor
struct WaveClientTests {

    private func makeClient(_ transport: WaveStubTransport, cache: URL? = nil) -> WaveClient {
        WaveClient(transport: transport, cacheDirectory: cache, endpoint: { WaveAPIFixtures.endpoint })
    }

    @Test("endpoint keeps the server path and takes Subsonic auth from a SwiftSonic URL")
    func endpointFromSwiftSonic() async throws {
        let serverURL = URL(string: "https://media.example:8443/nav/")!
        let sonic = SwiftSonicClient(serverURL: serverURL, username: "seva", password: "pw")
        let sample = try #require(sonic.coverArtURL(id: "wave"))
        let endpoint = try #require(WaveEndpoint(serverURL: serverURL, authURL: sample, headers: [:]))

        let url = try #require(endpoint.url(for: "state"))
        #expect(url.host == "media.example")
        #expect(url.port == 8443)
        #expect(url.path == "/nav/wave/api/v1/state")

        let query = WaveAPIFixtures.query(URLRequest(url: url))
        #expect(Set(query.keys) == ["u", "t", "s", "v", "c"])
        #expect(query["u"] == "seva")
        let salt = try #require(query["s"])
        let token = Insecure.MD5.hash(data: Data(("pw" + salt).utf8)).map { String(format: "%02x", $0) }.joined()
        #expect(query["t"] == token)
    }

    @Test("endpoint without a server path lands on /wave/api/v1")
    func endpointWithoutPath() throws {
        let sample = URL(string: "https://h/rest/getCoverArt.view?id=x&f=json&v=1.16.1&c=C&apiKey=k")!
        let endpoint = try #require(WaveEndpoint(serverURL: URL(string: "https://h")!, authURL: sample, headers: [:]))
        let url = try #require(endpoint.url(for: "map"))
        #expect(url.path == "/wave/api/v1/map")
        #expect(Set(WaveAPIFixtures.query(URLRequest(url: url)).keys) == ["v", "c", "apiKey"])
    }

    @Test("requests carry auth, custom headers, method and body")
    func requestShape() async throws {
        let reply = WaveAPIFixtures.ok(WaveAPIFixtures.state(["a"]))
        let transport = WaveStubTransport { _ in reply }
        let client = makeClient(transport)

        _ = try await client.state()
        _ = try await client.nudge(.up)
        _ = try await client.setCourse(x: 0.25, y: 0.75)
        _ = try await client.ask("злое для зала")
        _ = try await client.send(.finished, trackId: "a")
        _ = try await client.reset()
        _ = try await client.tune(WaveTune(flow: 0.25))

        let requests = transport.requests
        #expect(requests.map { $0.url!.path } == [
            "/nav/wave/api/v1/state", "/nav/wave/api/v1/nudge", "/nav/wave/api/v1/course",
            "/nav/wave/api/v1/ask", "/nav/wave/api/v1/event", "/nav/wave/api/v1/reset", "/nav/wave/api/v1/tune",
        ])
        #expect(requests.map { $0.httpMethod } == ["GET", "POST", "POST", "POST", "POST", "POST", "POST"])
        for request in requests {
            #expect(WaveAPIFixtures.query(request) == ["u": "seva", "t": "tok", "s": "salt", "v": "1.16.1", "c": "Cassette"])
            #expect(request.value(forHTTPHeaderField: "X-Proxy-Token") == "secret")
        }
        #expect(WaveAPIFixtures.bodyJSON(requests[1]) == ["dir": "up"])
        #expect(WaveAPIFixtures.bodyJSON(requests[2]) == ["x": "0.25", "y": "0.75"])
        #expect(WaveAPIFixtures.bodyJSON(requests[3]) == ["text": "злое для зала"])
        #expect(WaveAPIFixtures.bodyJSON(requests[4]) == ["id": "a", "type": "finished"])
        #expect(WaveAPIFixtures.bodyJSON(requests[6]) == ["flow": "0.25"])
        #expect(requests[1].value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(requests[3].timeoutInterval == 45)
        #expect(requests[1].timeoutInterval == 30)
    }

    @Test("picks sends the hour next to auth and decodes track fields flat with reason and loved")
    func picksRequest() async throws {
        let body = Data(#"""
        {"picks": [{"id": "p1", "title": "T", "artist": "A", "album": "B", "albumId": "al", "coverArt": null,
          "duration": 180, "x": 0.1, "y": 0.9, "energySource": "audiomuse", "isNew": false, "why": "",
          "artistId": "ar1", "songGenre": "Rock", "reason": "Любимое", "loved": true}], "energy": 0.5}
        """#.utf8)
        let transport = WaveStubTransport { _ in .init(status: 200, body: body) }
        let picks = try await makeClient(transport).picks(hour: 7)

        let request = try #require(transport.requests.first)
        #expect(request.url!.path == "/nav/wave/api/v1/picks")
        #expect(request.httpMethod == "GET")
        #expect(WaveAPIFixtures.query(request)["hour"] == "7")
        #expect(WaveAPIFixtures.query(request)["u"] == "seva")
        #expect(picks.count == 1)
        #expect(picks[0].id == "p1")
        #expect(picks[0].track.y == 0.9)
        #expect(picks[0].track.artistId == "ar1" && picks[0].track.songGenre == "Rock")
        #expect(picks[0].reason == "Любимое")
        #expect(picks[0].loved)
    }

    @Test("seed posts the track id and returns the new state")
    func seedRequest() async throws {
        let reply = WaveAPIFixtures.ok(WaveAPIFixtures.state(["s1", "s2"]))
        let transport = WaveStubTransport { _ in reply }
        let state = try await makeClient(transport).seed(trackId: "s1")

        let request = try #require(transport.requests.first)
        #expect(request.url!.path == "/nav/wave/api/v1/seed")
        #expect(request.httpMethod == "POST")
        #expect(WaveAPIFixtures.bodyJSON(request) == ["id": "s1"])
        #expect(state.queue.map(\.id) == ["s1", "s2"])
    }

    @Test("«Не в волну»: hidden и artist_hidden с days, unhide песни и исполнителя, GET /hidden с until null")
    func hideRequests() async throws {
        let hidden = Data(#"""
        {"songs": [{"id": "h1", "title": "T", "artist": "A", "album": "", "albumId": "", "coverArt": null,
          "duration": 180, "x": 0, "y": 0, "energySource": "audiomuse", "isNew": false, "why": ""}],
         "artists": [{"name": "Кино", "until": null}, {"name": "LL COOL J", "until": 1797638400}]}
        """#.utf8)
        let state = WaveAPIFixtures.ok(WaveAPIFixtures.state(["a"]))
        let transport = WaveStubTransport { request in
            request.url!.lastPathComponent == "hidden" ? .init(status: 200, body: hidden) : state
        }
        let client = makeClient(transport)

        _ = try await client.send(.hidden, trackId: "a")
        _ = try await client.send(.artistHidden, trackId: "a", days: 7)
        _ = try await client.send(.artistHidden, trackId: "a")
        _ = try await client.unhide(.song(id: "h1"))
        _ = try await client.unhide(.artist(name: "Кино"))
        let list = try await client.hidden()

        let requests = transport.requests
        #expect(requests.map { $0.url!.lastPathComponent } == ["event", "event", "event", "unhide", "unhide", "hidden"])
        #expect(requests.last?.httpMethod == "GET")
        #expect(WaveAPIFixtures.bodyJSON(requests[0]) == ["id": "a", "type": "hidden"])
        #expect(WaveAPIFixtures.bodyJSON(requests[1]) == ["id": "a", "type": "artist_hidden", "days": "7"])
        #expect(WaveAPIFixtures.bodyJSON(requests[2]) == ["id": "a", "type": "artist_hidden"])
        #expect(WaveAPIFixtures.bodyJSON(requests[3]) == ["id": "h1"])
        #expect(WaveAPIFixtures.bodyJSON(requests[4]) == ["artist": "Кино"])
        #expect(list.songs.map(\.id) == ["h1"])
        #expect(list.artists == [.init(name: "Кино", until: nil), .init(name: "LL COOL J", until: 1797638400)])
        #expect(list.count == 3)
        #expect(list.removing(.artist(name: "Кино")).artists.map(\.name) == ["LL COOL J"])
        #expect(list.removing(.song(id: "h1")).songs.isEmpty)
    }

    @Test("map is cached by ETag: 304 returns the cached map, and the disk cache survives a new client")
    func mapETag() async throws {
        let cache = WaveAPIFixtures.tempDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        let fresh = WaveAPIFixtures.ok(WaveAPIFixtures.map, headers: ["ETag": "\"e1\""])
        let transport = WaveStubTransport { request in
            if request.value(forHTTPHeaderField: "If-None-Match") == "\"e1\"" {
                return WaveStubTransport.Reply(status: 304)
            }
            return fresh
        }
        let client = makeClient(transport, cache: cache)

        #expect(await client.cachedMap() == nil)
        #expect(try await client.map() == WaveAPIFixtures.map)
        #expect(transport.requests[0].value(forHTTPHeaderField: "If-None-Match") == nil)
        #expect(try await client.map() == WaveAPIFixtures.map)
        #expect(transport.requests[1].value(forHTTPHeaderField: "If-None-Match") == "\"e1\"")

        let relaunched = makeClient(transport, cache: cache)
        #expect(await relaunched.cachedMap() == WaveAPIFixtures.map)
        #expect(try await relaunched.map() == WaveAPIFixtures.map)
        #expect(transport.requests[2].value(forHTTPHeaderField: "If-None-Match") == "\"e1\"")
    }

    @Test("statuses map to client errors")
    func errorMapping() async throws {
        let cases: [(WaveStubTransport.Reply, WaveClientError)] = [
            (.init(status: 401, body: Data(#"{"error": "auth"}"#.utf8)), .unauthorized),
            (.init(status: 400, body: Data(#"{"error": "dir: up | down"}"#.utf8)), .badRequest("dir: up | down")),
            (.init(status: 503, body: Data(#"{"error": "down"}"#.utf8)), .server(status: 503)),
            (.init(status: 200, body: Data("not json".utf8)), .invalidResponse),
            // Сервиса на сервере нет: 404, страница вместо JSON, редирект на страницу Navidrome.
            (.init(status: 404), .absent),
            (.init(status: 200, body: Data("\n<!doctype html>".utf8)), .absent),
            (.init(status: 200, body: Data("app".utf8), headers: ["Content-Type": "text/html; charset=utf-8"]), .absent),
            (.init(status: 200, body: Data("{}".utf8), url: URL(string: "https://wave.test:8443/app/")!), .absent),
            // Чужая страница входа (Wi-Fi, Cloudflare Access) и упавший прокси о волне не говорят.
            (.init(status: 200, body: Data("<html>".utf8), url: URL(string: "https://login.test/")!), .invalidResponse),
            (.init(status: 502, body: Data("<html>".utf8), headers: ["Content-Type": "text/html"]), .server(status: 502)),
        ]
        for (reply, expected) in cases {
            let client = makeClient(WaveStubTransport { _ in reply })
            await #expect(throws: expected) { _ = try await client.state() }
        }
        let offline = makeClient(WaveStubTransport { _ in throw URLError(.notConnectedToInternet) })
        await #expect(throws: WaveClientError.unreachable) { _ = try await offline.nudge(.down) }
    }

    @Test("log description of a network error carries no URL and no token")
    func logDescriptionHidesToken() {
        let raw = "https://music.example/wave/api/v1/state?u=me&t=secret&s=salt"
        let url = URL(string: raw)!
        let error = URLError(.timedOut, userInfo: [NSURLErrorFailingURLErrorKey: url, NSURLErrorFailingURLStringErrorKey: raw])
        #expect(String(describing: error).contains("secret"))   // то, что раньше уходило в лог
        let bridged: Error = NSError(domain: NSURLErrorDomain, code: URLError.timedOut.rawValue,
                                     userInfo: [NSURLErrorFailingURLStringErrorKey: raw])
        for described in [WaveLog.describe(error), WaveLog.describe(bridged)] {
            #expect(!described.contains("secret"))
            #expect(!described.contains("music.example"))
            #expect(described == "URLError \(URLError.timedOut.rawValue)")
        }
    }
}

// MARK: - Live (WAVE_LIVE=<адрес сервера>)

/// Против настоящего сервера волны. Не в обычном прогоне: `TEST_RUNNER_WAVE_LIVE=https://<сервер> xcodebuild test …`.
@Suite("Wave live server", .serialized, .enabled(if: ProcessInfo.processInfo.environment["WAVE_LIVE"] != nil))
@MainActor
struct WaveLiveTests {

    private func realHome() -> String {
        guard let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir else { return NSHomeDirectory() }
        return String(cString: dir)
    }

    @Test("map, state and nudge against the live server")
    func liveRoundTrip() async throws {
        let passwordFile = realHome() + "/.secrets/navidrome-seva.txt"
        let password = try String(contentsOfFile: passwordFile, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let serverURL = try #require(URL(string: ProcessInfo.processInfo.environment["WAVE_LIVE"] ?? ""))
        let sonic = SwiftSonicClient(serverURL: serverURL, username: "seva", password: password)
        let sample = try #require(sonic.coverArtURL(id: "wave"))
        let endpoint = try #require(WaveEndpoint(serverURL: serverURL, authURL: sample, headers: [:]))
        let client = WaveClient(cacheDirectory: nil, endpoint: { endpoint })

        let map = try await client.map()
        #expect(map.albums.count >= 300)

        let state = try await client.state()
        #expect(state.queue.count >= 10)

        let base = try await client.reset()
        do {
            let nudged = try await client.nudge(.up)
            #expect(nudged.course.y > base.course.y)
            #expect(nudged.queue.first?.id == base.queue.first?.id)
        } catch {
            _ = try? await client.reset()
            throw error
        }
        let restored = try await client.reset()
        #expect(restored.isDefault)
    }
}
