import Foundation
import OSLog
import SwiftSonic

/// Поиск по каталогам (Яндекс Музыка, Apple Music) под поиском библиотеки и скачивание песни на сервер.
/// Тап: сервер качает, Navidrome её видит, она играет. Последний тап играет, ранние только докачиваются.
@Observable
@MainActor
final class SongFetchModel {
    nonisolated static let searchDebounce: Duration = .milliseconds(500)
    nonisolated static let pollInterval: Duration = .seconds(1)
    /// Столько опросов подряд без ответа сервера — загрузка считается потерянной.
    nonisolated static let pollFailuresAllowed = 5

    enum Search: Equatable {
        case idle
        case loading
        /// `refreshing`: идёт новый запрос, старые строки остаются под ним.
        case results([CatalogTrack], refreshing: Bool)
        case failed
    }

    enum Row: Equatable {
        case queued, downloading, importing, ready
        case failed
    }

    private(set) var search: Search = .idle
    /// Состояние строки по `CatalogTrack.id`; нет записи = можно скачать.
    private(set) var rows: [String: Row] = [:]
    /// Опрос загрузки по `CatalogTrack.id`: тесты ждут его, а не время.
    private(set) var pollTasks: [String: Task<Void, Never>] = [:]

    private let client: SongFetchClient
    private let isOnline: () -> Bool
    /// `inLibrary`: песня была в библиотеке до тапа (волна её знает); свежескачанная играет одна.
    private let play: (DisplayableSong, _ inLibrary: Bool) async -> Void
    private let showError: (String) -> Void
    private let debounce: Duration
    private let pollInterval: Duration
    private var query = ""
    private var jobIds: [String: String] = [:]
    private var downloaded: [String: DisplayableSong] = [:]
    private var lastTap: String?

    init(client: SongFetchClient, isOnline: @escaping () -> Bool,
         play: @escaping (DisplayableSong, _ inLibrary: Bool) async -> Void,
         showError: @escaping (String) -> Void,
         debounce: Duration = searchDebounce, pollInterval: Duration = pollInterval) {
        self.client = client
        self.isOnline = isOnline
        self.play = play
        self.showError = showError
        self.debounce = debounce
        self.pollInterval = pollInterval
    }

    // MARK: - Search

    func search(query raw: String) async {
        let q = raw.trimmingCharacters(in: .whitespaces)
        query = q
        guard !q.isEmpty, isOnline() else {
            search = .idle
            return
        }
        // Сразу, не после паузы: иначе пустая библиотека на полсекунды выглядит как «ничего нет».
        if case .results(let old, _) = search {
            search = .results(old, refreshing: true)
        } else {
            search = .loading
        }
        do { try await Task.sleep(for: debounce) } catch { return }
        guard q == query else { return }
        do {
            let found = try await client.search(q)
            guard q == query, !Task.isCancelled else { return }
            search = .results(found, refreshing: false)
        } catch {
            guard q == query, !(error is CancellationError) else { return }
            switch error as? WaveClientError {
            case .notConfigured, .server(status: 404): search = .idle   // на сервере нет сервиса
            default: search = .failed
            }
        }
    }

    func retrySearch() async {
        let q = query
        search = .idle
        await search(query: q)
    }

    // MARK: - Fetch

    func tap(_ track: CatalogTrack) {
        lastTap = track.id
        if let song = downloaded[track.id] {
            Task { await play(song, false) }
            return
        }
        switch rows[track.id] {
        case .queued, .downloading, .importing: return
        default: break
        }
        rows[track.id] = .queued
        pollTasks[track.id] = Task { await run(track) }
    }

    func cancel(_ track: CatalogTrack) async {
        guard let jobId = jobIds[track.id] else {
            pollTasks[track.id]?.cancel()
            rows[track.id] = nil
            return
        }
        do {
            let job = try await client.cancel(jobId)
            if job.state == .ready, let song = job.song {
                finish(track, song: song)
            } else {
                rows[track.id] = nil
            }
        } catch {
            showError("Не удалось отменить загрузку")
        }
    }

    private func run(_ track: CatalogTrack) async {
        var job: FetchJob
        do {
            job = try await client.fetch(track)
        } catch {
            Logger.wave.error("SongFetch start failed: \(WaveLog.describe(error), privacy: .public)")
            fail(track)
            return
        }
        if job.state == .ready, let song = job.song {
            rows[track.id] = nil
            if lastTap == track.id { await play(DisplayableSong(from: song), true) }
            return
        }
        guard rows[track.id] != nil else {   // отменили, пока сервер принимал загрузку
            _ = try? await client.cancel(job.id)
            return
        }
        jobIds[track.id] = job.id
        var failures = 0
        while !job.isDone {
            if rows[track.id] == nil { return }   // отменили, пока ждали
            rows[track.id] = Self.row(for: job.state)
            do { try await Task.sleep(for: pollInterval) } catch { return }
            do {
                job = try await client.job(job.id)
                failures = 0
            } catch {
                failures += 1
                if failures >= Self.pollFailuresAllowed {
                    fail(track)
                    return
                }
            }
        }
        switch job.state {
        case .ready:
            guard let song = job.song else { return fail(track) }
            finish(track, song: song)
            if lastTap == track.id, let song = downloaded[track.id] { await play(song, false) }
        case .cancelled:
            rows[track.id] = nil
        default:
            Logger.wave.error("SongFetch failed on server: \(job.error ?? "", privacy: .public)")
            fail(track)
        }
    }

    private func finish(_ track: CatalogTrack, song: Song) {
        downloaded[track.id] = DisplayableSong(from: song)
        rows[track.id] = .ready
    }

    private func fail(_ track: CatalogTrack) {
        rows[track.id] = .failed
    }

    private static func row(for state: FetchJob.State) -> Row {
        switch state {
        case .queued: .queued
        case .downloading: .downloading
        case .importing: .importing
        case .ready: .ready
        case .failed, .cancelled: .failed
        }
    }
}
