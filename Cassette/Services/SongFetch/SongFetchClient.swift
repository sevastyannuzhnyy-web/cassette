// В App Store поиска по чужим каталогам нет: сборка с MOOZIG_STORE его не содержит.
#if !MOOZIG_STORE
import Foundation
import OSLog
import SwiftSonic

// Клиент поиска любой песни (docs/song-fetch-api.md): каталоги Яндекс Музыки и Apple Music на сервере Moozig,
// скачивание в библиотеку Navidrome. Не Subsonic, поэтому транспорт и авторизация те же, что у волны.

/// Песня каталога: ещё не в библиотеке или уже там (`songId`).
nonisolated struct CatalogTrack: Decodable, Hashable, Identifiable, Sendable {
    enum Source: String, Decodable, Sendable { case yandex, apple }

    let source: Source
    let trackId: String
    let title: String
    let artist: String
    let album: String
    let year: Int?
    let duration: Int
    let cover: URL?
    let explicit: Bool
    /// Песня Navidrome, если она уже в библиотеке.
    let songId: String?

    var id: String { source.rawValue + ":" + trackId }

    private enum CodingKeys: String, CodingKey {
        case source, title, artist, album, year, duration, cover, explicit, songId
        case trackId = "id"
    }
}

/// Загрузка на сервере.
nonisolated struct FetchJob: Decodable, Sendable {
    enum State: String, Decodable, Sendable { case queued, downloading, importing, ready, failed, cancelled }

    let id: String
    let state: State
    /// Песня Subsonic, когда `ready`.
    let song: Song?
    let error: String?

    var isDone: Bool { [.ready, .failed, .cancelled].contains(state) }
}

extension JSONDecoder {
    /// Song из getSong несёт даты Navidrome (`created` с наносекундами): разбор как в SwiftSonic.
    nonisolated static var songFetch: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { dec in
            let string = try dec.singleValueContainer().decode(String.self)
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = fractional.date(from: string) ?? ISO8601DateFormatter().date(from: string) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: dec.codingPath, debugDescription: "date \(string)"))
        }
        return decoder
    }
}

@MainActor
final class SongFetchClient {
    nonisolated static let apiPath = "/get/api/v1"

    private struct FetchBody: Encodable { let source: String; let id: String }
    private struct SearchReply: Decodable { let results: [CatalogTrack] }

    private let transport: any WaveTransport
    private let endpoint: @Sendable () async throws -> WaveEndpoint

    /// `endpoint` — адрес волны (`…/wave/api/v1`): сервис поиска живёт рядом, на `…/get/api/v1`.
    init(transport: any WaveTransport = URLSessionWaveTransport(), endpoint: @escaping @Sendable () async throws -> WaveEndpoint) {
        self.transport = transport
        self.endpoint = endpoint
    }

    func search(_ query: String) async throws -> [CatalogTrack] {
        let data = try await send("search", method: "GET", query: [URLQueryItem(name: "q", value: query)])
        return try decode(SearchReply.self, data).results
    }

    func fetch(_ track: CatalogTrack) async throws -> FetchJob {
        let body = try JSONEncoder().encode(FetchBody(source: track.source.rawValue, id: track.trackId))
        return try decode(FetchJob.self, try await send("fetch", method: "POST", body: body))
    }

    func job(_ id: String) async throws -> FetchJob {
        try decode(FetchJob.self, try await send("fetch/\(id)", method: "GET"))
    }

    func cancel(_ id: String) async throws -> FetchJob {
        try decode(FetchJob.self, try await send("fetch/\(id)/cancel", method: "POST", body: Data("{}".utf8)))
    }

    // MARK: - Plumbing

    /// Адрес сервиса из адреса волны: тот же сервер, авторизация и заголовки.
    nonisolated static func endpoint(fromWave wave: WaveEndpoint) -> WaveEndpoint? {
        guard var comps = URLComponents(url: wave.baseURL, resolvingAgainstBaseURL: false),
              comps.path.hasSuffix(WaveEndpoint.apiPath) else { return nil }
        comps.path = String(comps.path.dropLast(WaveEndpoint.apiPath.count)) + apiPath
        guard let url = comps.url else { return nil }
        return WaveEndpoint(baseURL: url, authQuery: wave.authQuery, headers: wave.headers)
    }

    private func send(_ path: String, method: String, query: [URLQueryItem] = [], body: Data? = nil) async throws -> Data {
        let wave: WaveEndpoint
        do {
            wave = try await endpoint()
        } catch CassetteError.credentialsRejected {
            throw WaveClientError.unauthorized
        } catch {
            throw WaveClientError.notConfigured
        }
        guard let ep = Self.endpoint(fromWave: wave), let base = ep.url(for: path),
              var comps = URLComponents(url: base, resolvingAgainstBaseURL: false) else { throw WaveClientError.notConfigured }
        comps.queryItems = (comps.queryItems ?? []) + query
        guard let url = comps.url else { throw WaveClientError.notConfigured }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: WaveClient.requestTimeout)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        for (key, value) in ep.headers { request.setValue(value, forHTTPHeaderField: key) }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        let (data, http): (Data, HTTPURLResponse)
        do {
            (data, http) = try await transport.send(request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            Logger.wave.error("SongFetch /\(path, privacy: .public) unreachable: \(WaveLog.describe(error), privacy: .public)")
            throw WaveClientError.unreachable
        }
        // 404 тут бывает и у живого сервиса (загрузка забыта), поэтому остаётся статусом.
        if http.isForeign(to: request, apiPath: Self.apiPath, body: data) { throw WaveClientError.absent }
        switch http.statusCode {
        case 200..<300: return data
        case 401: throw WaveClientError.unauthorized
        case 400:
            let message = (try? JSONDecoder().decode([String: String].self, from: data))?["error"] ?? ""
            throw WaveClientError.badRequest(message)
        default:
            Logger.wave.error("SongFetch /\(path, privacy: .public) status \(http.statusCode)")
            throw WaveClientError.server(status: http.statusCode)
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do {
            return try JSONDecoder.songFetch.decode(type, from: data)
        } catch {
            Logger.wave.error("SongFetch response undecodable: \(WaveLog.describe(error), privacy: .public)")
            throw WaveClientError.invalidResponse
        }
    }
}
#endif
