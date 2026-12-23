import CryptoKit
import Foundation
import OSLog
import SwiftSonic

// Клиент Wave API (docs/wave-api.md). Wave не Subsonic, поэтому свой URLSession-транспорт, как у
// ListenBrainz; авторизация та же, что у Navidrome, берётся из готового URL SwiftSonic.

extension Logger {
    nonisolated static let wave = Logger(subsystem: "app.cassette.wave", category: "Wave")
}

/// Ошибка для лога волны без URL: описание URLError (и NSError с ним) несёт адрес запроса
/// с `u, t, s`, поэтому в лог идут только тип, домен и код.
nonisolated enum WaveLog {
    static func describe(_ error: Error) -> String {
        switch error {
        case let error as URLError: return "URLError \(error.code.rawValue)"
        case let error as WaveClientError: return "WaveClientError.\(error.caseName)"
        case is CancellationError: return "CancellationError"
        case let error as DecodingError: return "DecodingError at \(decodingPath(error))"
        default:
            let ns = error as NSError
            return "\(type(of: error)) \(ns.domain) \(ns.code)"
        }
    }

    /// Путь к полю JSON, на котором споткнулся разбор: ключи ответа, не данные.
    private static func decodingPath(_ error: DecodingError) -> String {
        let context: DecodingError.Context?
        switch error {
        case .typeMismatch(_, let c), .valueNotFound(_, let c), .dataCorrupted(let c): context = c
        case .keyNotFound(let key, let c): context = .init(codingPath: c.codingPath + [key], debugDescription: "")
        @unknown default: context = nil
        }
        let path = context?.codingPath.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".") ?? ""
        return path.isEmpty ? "root" : path
    }
}

nonisolated enum WaveClientError: Error, Equatable {
    /// Нет активного сервера или из него не собрать адрес волны.
    case notConfigured
    /// 401: сервер волны не принял вход Subsonic.
    case unauthorized
    /// 400: клиент прислал неверный ввод (баг клиента), текст сервера.
    case badRequest(String)
    /// 5xx и прочие неожиданные статусы.
    case server(status: Int)
    /// Сеть: нет связи, таймаут, TLS.
    case unreachable
    /// Ответ не разобрать.
    case invalidResponse
    /// Сервер отвечает, а сервиса на нём нет: 404, страница вместо JSON или редирект прочь.
    case absent

    /// Имя без связанных значений: текст 400 от сервера в лог не нужен.
    var caseName: String {
        switch self {
        case .notConfigured: "notConfigured"
        case .unauthorized: "unauthorized"
        case .badRequest: "badRequest"
        case .server(let status): "server(\(status))"
        case .unreachable: "unreachable"
        case .invalidResponse: "invalidResponse"
        case .absent: "absent"
        }
    }
}

/// Адрес волны и авторизация для одного запроса.
nonisolated struct WaveEndpoint: Sendable, Equatable {
    /// `…/wave/api/v1`.
    let baseURL: URL
    /// `u, t, s, v, c` (или `apiKey`) из URL SwiftSonic.
    let authQuery: [URLQueryItem]
    /// Кастомные заголовки сервера (Cloudflare Access и т. п.). Секреты: не логировать.
    let headers: [String: String]

    static let apiPath = "/wave/api/v1"
    private static let authParameterNames: Set<String> = ["u", "t", "s", "p", "v", "c", "apiKey"]

    init(baseURL: URL, authQuery: [URLQueryItem], headers: [String: String]) {
        self.baseURL = baseURL
        self.authQuery = authQuery
        self.headers = headers
    }

    /// `serverURL` — адрес Navidrome (с возможным path), `authURL` — любой авторизованный URL SwiftSonic.
    init?(serverURL: URL, authURL: URL, headers: [String: String]) {
        guard var base = URLComponents(url: serverURL, resolvingAgainstBaseURL: false),
              let items = URLComponents(url: authURL, resolvingAgainstBaseURL: false)?.queryItems
        else { return nil }
        var path = base.path
        while path.hasSuffix("/") { path.removeLast() }
        base.path = path + Self.apiPath
        base.query = nil
        base.fragment = nil
        let auth = items.filter { Self.authParameterNames.contains($0.name) }
        guard let url = base.url, !auth.isEmpty else { return nil }
        self.init(baseURL: url, authQuery: auth, headers: headers)
    }

    func url(for path: String) -> URL? {
        guard var comps = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else { return nil }
        comps.path += "/" + path
        comps.queryItems = authQuery
        return comps.url
    }

    /// Ключ кэша карты: сервер + пользователь, без токена.
    var cacheKey: String {
        let user = authQuery.first { $0.name == "u" }?.value ?? "apiKey"
        return baseURL.absoluteString + "|" + user
    }

    /// Адрес и авторизация активного сервера.
    static func live(server: any ServerServiceProtocol) async throws -> WaveEndpoint {
        let client = try await server.makeSwiftSonicClient()
        let headers = try await server.activeCredentials().customHeaders
        let serverURL = await client.configuration.serverURL
        guard let sample = client.coverArtURL(id: "wave"),
              let endpoint = WaveEndpoint(serverURL: serverURL, authURL: sample, headers: headers)
        else { throw WaveClientError.notConfigured }
        return endpoint
    }
}

protocol WaveTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

extension HTTPURLResponse {
    /// Успешный ответ того же сервера, но не сервиса на `apiPath`: Navidrome без волны уводит незнакомый
    /// путь на свою страницу. Чужой хост (вход в Wi-Fi, Cloudflare Access) об этом ничего не говорит.
    nonisolated func isForeign(to request: URLRequest, apiPath: String, body: Data) -> Bool {
        guard (200..<300).contains(statusCode), url?.host() == request.url?.host() else { return false }
        return url?.path().contains(apiPath) != true || mimeType == "text/html"
            || body.first { !$0.isASCIISpace } == UInt8(ascii: "<")
    }
}

private extension UInt8 {
    nonisolated var isASCIISpace: Bool { self == 0x20 || (0x09...0x0D).contains(self) }
}

/// Таймаут запроса задаёт сам `URLRequest` (30 с, /ask 45 с). Без URLCache: ETag карты ведёт клиент.
nonisolated struct URLSessionWaveTransport: WaveTransport {
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = WaveClient.requestTimeout
        config.timeoutIntervalForResource = 60
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config)
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }
}

@MainActor
final class WaveClient {
    nonisolated static let requestTimeout: TimeInterval = 30
    nonisolated static let askTimeout: TimeInterval = 45

    private struct CachedMap: Codable {
        let etag: String?
        let map: WaveMap
    }
    private struct CourseBody: Encodable { let x: Double; let y: Double }
    private struct NudgeBody: Encodable { let dir: WaveNudge }
    private struct AskBody: Encodable { let text: String }
    private struct EventBody: Encodable { let id: String; let type: WaveEvent; var days: Int? }
    private struct SeedBody: Encodable { let id: String }
    private struct VibeBody: Encodable { let id: String }
    private struct UnhideBody: Encodable { var id: String?; var artist: String? }
    private struct ErrorBody: Decodable { let error: String }

    private let transport: any WaveTransport
    private let endpoint: @Sendable () async throws -> WaveEndpoint
    private let cacheDirectory: URL?
    private var memoryCache: (key: String, value: CachedMap)?

    /// `cacheDirectory` nil — карта только в памяти.
    init(
        transport: any WaveTransport = URLSessionWaveTransport(),
        cacheDirectory: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first,
        endpoint: @escaping @Sendable () async throws -> WaveEndpoint
    ) {
        self.transport = transport
        self.cacheDirectory = cacheDirectory
        self.endpoint = endpoint
    }

    // MARK: - Map

    /// Карта из кэша (память, потом диск) без сети.
    func cachedMap() async -> WaveMap? {
        guard let endpoint = try? await endpoint() else { return memoryCache?.value.map }
        return cached(for: endpoint.cacheKey)?.map
    }

    /// GET /map с If-None-Match; 304 отдаёт кэш.
    func map() async throws -> WaveMap {
        let endpoint = try await resolveEndpoint()
        let cached = cached(for: endpoint.cacheKey)
        var request = try makeRequest(endpoint, "map", method: "GET")
        if let etag = cached?.etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        let (data, http) = try await perform(request)
        if http.statusCode == 304 {
            guard let cached else { throw WaveClientError.invalidResponse }
            return cached.map
        }
        let map = try decode(WaveMap.self, from: data)
        store(CachedMap(etag: http.value(forHTTPHeaderField: "ETag"), map: map), key: endpoint.cacheKey)
        return map
    }

    // MARK: - State

    func state() async throws -> WaveState {
        try await call("state", method: "GET", body: Optional<CourseBody>.none)
    }

    func setCourse(x: Double, y: Double) async throws -> WaveState {
        try await call("course", body: CourseBody(x: x, y: y))
    }

    func nudge(_ dir: WaveNudge) async throws -> WaveState {
        try await call("nudge", body: NudgeBody(dir: dir))
    }

    func reset() async throws -> WaveState {
        try await call("reset", body: Optional<CourseBody>.none)
    }

    /// POST /tune: ручки «Похожие на эту ↔ Разные» и «Незнакомых песен».
    func tune(_ tune: WaveTune) async throws -> WaveState {
        try await call("tune", body: tune)
    }

    func ask(_ text: String) async throws -> WaveState {
        try await call("ask", body: AskBody(text: text), timeout: Self.askTimeout)
    }

    /// `days` только у artistHidden: исполнитель на столько суток, без него навсегда.
    func send(_ event: WaveEvent, trackId: String, days: Int? = nil) async throws -> WaveState {
        try await call("event", body: EventBody(id: trackId, type: event, days: days))
    }

    /// POST /unhide: песня или исполнитель снова в волне.
    func unhide(_ target: WaveHideTarget) async throws -> WaveState {
        switch target {
        case .song(let id): try await call("unhide", body: UnhideBody(id: id))
        case .artist(let name): try await call("unhide", body: UnhideBody(artist: name))
        }
    }

    /// GET /hidden: что не идёт в волну.
    func hidden() async throws -> WaveHiddenList {
        let endpoint = try await resolveEndpoint()
        let (data, _) = try await perform(try makeRequest(endpoint, "hidden", method: "GET"))
        return try decode(WaveHiddenList.self, from: data)
    }

    /// GET /picks: подборка «Что включить?» под час суток человека; каждый вызов новая.
    func picks(hour: Int) async throws -> [WavePick] {
        let endpoint = try await resolveEndpoint()
        var request = try makeRequest(endpoint, "picks", method: "GET")
        if let url = request.url, var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            comps.queryItems = (comps.queryItems ?? []) + [URLQueryItem(name: "hour", value: String(hour))]
            request.url = comps.url
        }
        let (data, _) = try await perform(request)
        return try decode(WavePicks.self, from: data).picks
    }

    /// POST /seed: волна от выбранного трека, он первый в очереди.
    func seed(trackId: String) async throws -> WaveState {
        try await call("seed", body: SeedBody(id: trackId))
    }

    /// GET /vibes: вайбы библиотеки без заглушённых дизлайками.
    func vibes() async throws -> WaveVibes {
        let endpoint = try await resolveEndpoint()
        let (data, _) = try await perform(try makeRequest(endpoint, "vibes", method: "GET"))
        return try decode(WaveVibes.self, from: data)
    }

    /// POST /vibe: волна в вайб, его трек первый в очереди.
    func vibe(id: String) async throws -> WaveState {
        try await call("vibe", body: VibeBody(id: id))
    }

    // MARK: - Plumbing

    private func call<Body: Encodable>(
        _ path: String,
        method: String = "POST",
        body: Body?,
        timeout: TimeInterval = WaveClient.requestTimeout
    ) async throws -> WaveState {
        let endpoint = try await resolveEndpoint()
        var request = try makeRequest(endpoint, path, method: method, timeout: timeout)
        if method == "POST" {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try body.map { try JSONEncoder().encode($0) } ?? Data("{}".utf8)
        }
        let (data, _) = try await perform(request)
        return try decode(WaveState.self, from: data)
    }

    private func resolveEndpoint() async throws -> WaveEndpoint {
        do {
            return try await endpoint()
        } catch let error as WaveClientError {
            throw error
        } catch CassetteError.credentialsRejected {
            throw WaveClientError.unauthorized
        } catch {
            Logger.wave.error("Wave endpoint unavailable: \(WaveLog.describe(error), privacy: .public)")
            throw WaveClientError.notConfigured
        }
    }

    private func makeRequest(
        _ endpoint: WaveEndpoint,
        _ path: String,
        method: String,
        timeout: TimeInterval = WaveClient.requestTimeout
    ) throws -> URLRequest {
        guard let url = endpoint.url(for: path) else { throw WaveClientError.notConfigured }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        for (key, value) in endpoint.headers { request.setValue(value, forHTTPHeaderField: key) }
        return request
    }

    /// Статус → ошибка. URL с токеном в лог не пишется, только путь.
    private func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let path = request.url?.lastPathComponent ?? "?"
        let data: Data
        let http: HTTPURLResponse
        do {
            (data, http) = try await transport.send(request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            Logger.wave.error("Wave /\(path, privacy: .public) unreachable: \(WaveLog.describe(error), privacy: .public)")
            throw WaveClientError.unreachable
        }
        if http.statusCode == 404 || http.isForeign(to: request, apiPath: WaveEndpoint.apiPath, body: data) {
            Logger.wave.notice("Wave /\(path, privacy: .public) absent, status \(http.statusCode)")
            throw WaveClientError.absent
        }
        switch http.statusCode {
        case 200..<300, 304:
            return (data, http)
        case 401:
            Logger.wave.error("Wave /\(path, privacy: .public) 401")
            throw WaveClientError.unauthorized
        case 400:
            let message = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error ?? ""
            Logger.wave.fault("Wave /\(path, privacy: .public) 400: \(message, privacy: .public)")
            throw WaveClientError.badRequest(message)
        default:
            Logger.wave.error("Wave /\(path, privacy: .public) status \(http.statusCode)")
            throw WaveClientError.server(status: http.statusCode)
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            Logger.wave.error("Wave response undecodable (\(String(describing: T.self), privacy: .public)): \(WaveLog.describe(error), privacy: .public)")
            throw WaveClientError.invalidResponse
        }
    }

    // MARK: - Map cache

    private func cacheFile(for key: String) -> URL? {
        let digest = SHA256.hash(data: Data(key.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return cacheDirectory?.appendingPathComponent("wave-map-\(digest).json")
    }

    private func cached(for key: String) -> CachedMap? {
        if let memoryCache, memoryCache.key == key { return memoryCache.value }
        guard let file = cacheFile(for: key),
              let data = try? Data(contentsOf: file),
              let value = try? JSONDecoder().decode(CachedMap.self, from: data)
        else { return nil }
        memoryCache = (key, value)
        return value
    }

    private func store(_ value: CachedMap, key: String) {
        memoryCache = (key, value)
        guard let file = cacheFile(for: key), let data = try? JSONEncoder().encode(value) else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
        } catch {
            Logger.wave.error("Wave map cache write failed: \(WaveLog.describe(error), privacy: .public)")
        }
    }
}
