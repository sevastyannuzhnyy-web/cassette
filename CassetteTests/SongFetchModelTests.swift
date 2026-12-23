import Foundation
import SwiftSonic
import Testing
@testable import Cassette

// Поиск любой песни: клиент /get/api/v1 и модель скачивания (готово, ошибка, отмена, докачанная встаёт следующей).

@MainActor
private final class Played {
    var songs: [(id: String, inLibrary: Bool)] = []
    var next: [String] = []
    var errors: [String] = []
}

nonisolated private func json(_ s: String) -> WaveStubTransport.Reply { .init(status: 200, body: Data(s.utf8)) }

nonisolated private let trackJSON = #"{"source":"yandex","id":"42","title":"Звезда","artist":"КИНО","album":"Легенда","year":2018,"duration":268,"cover":null,"explicit":false,"songId":null}"#
nonisolated private let songJSON = #"{"id":"nd-7","title":"Звезда","isDir":false,"artist":"КИНО","suffix":"flac","duration":268,"created":"2026-12-14T18:29:54.220528175Z"}"#

nonisolated private func job(_ state: String, song: Bool = false, error: String? = nil) -> String {
    #"{"id":"job1","source":"yandex","trackId":"42","state":"\#(state)","song":\#(song ? songJSON : "null"),"error":\#(error.map { "\"\($0)\"" } ?? "null")}"#
}

@MainActor
private func makeModel(_ transport: WaveStubTransport, played: Played, online: Bool = true) -> SongFetchModel {
    SongFetchModel(
        client: SongFetchClient(transport: transport, endpoint: { WaveAPIFixtures.endpoint }),
        isOnline: { online },
        play: { song, inLibrary in played.songs.append((song.id, inLibrary)) },
        arrived: { played.next.append($0.id) },
        showError: { played.errors.append($0) },
        debounce: .zero, pollInterval: .milliseconds(1)
    )
}

private func track() throws -> CatalogTrack {
    try JSONDecoder().decode(CatalogTrack.self, from: Data(trackJSON.utf8))
}

@MainActor
@Suite struct SongFetchModelTests {
    @Test func endpointLivesNextToWave() throws {
        let ep = try #require(SongFetchClient.endpoint(fromWave: WaveAPIFixtures.endpoint))
        #expect(ep.baseURL.absoluteString == "https://wave.test:8443/nav/get/api/v1")
        #expect(ep.authQuery == WaveAPIFixtures.endpoint.authQuery)
        #expect(ep.headers == ["X-Proxy-Token": "secret"])
    }

    @Test func searchSendsQueryAndShowsResults() async throws {
        let transport = WaveStubTransport { _ in json(#"{"results":[\#(trackJSON)]}"#) }
        let model = makeModel(transport, played: Played())
        await model.search(query: " кино звезда ")
        #expect(model.search == .results([try track()], refreshing: false))
        let url = try #require(transport.requests.first?.url)
        #expect(url.path == "/nav/get/api/v1/search")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items.contains(URLQueryItem(name: "q", value: "кино звезда")))
        #expect(items.contains(URLQueryItem(name: "u", value: "seva")))
    }

    @Test func searchFailureAndOfflineAndEmpty() async throws {
        let model = makeModel(WaveStubTransport { _ in .init(status: 502) }, played: Played())
        await model.search(query: "x")
        #expect(model.search == .failed)
        await model.search(query: "")
        #expect(model.search == .idle)
        let offline = makeModel(WaveStubTransport { _ in Issue.record("сеть офлайн"); return json("{}") }, played: Played(), online: false)
        await offline.search(query: "x")
        #expect(offline.search == .idle)
        let empty = makeModel(WaveStubTransport { _ in json(#"{"results":[]}"#) }, played: Played())
        await empty.search(query: "zzz")
        #expect(empty.search == .results([], refreshing: false))
    }

    @Test func serverWithoutServiceStaysQuiet() async throws {
        // Сервер без getsong (чужой Navidrome): не «каталоги не ответили» на каждый запрос, а тишина.
        // Navidrome уводит незнакомый путь на свою страницу.
        let page = WaveStubTransport.Reply(status: 200, body: Data("<!doctype html>".utf8), url: URL(string: "https://wave.test:8443/app/")!)
        for reply in [WaveStubTransport.Reply(status: 404), page] {
            let model = makeModel(WaveStubTransport { _ in reply }, played: Played())
            await model.search(query: "x")
            #expect(model.search == .idle)
        }
    }

    @Test func loadingShowsBeforeDebounceEnds() async throws {
        let model = SongFetchModel(
            client: SongFetchClient(transport: WaveStubTransport { _ in json(#"{"results":[]}"#) }, endpoint: { WaveAPIFixtures.endpoint }),
            isOnline: { true }, play: { _, _ in }, arrived: { _ in }, showError: { _ in },
            debounce: .seconds(60), pollInterval: .milliseconds(1)
        )
        let task = Task { await model.search(query: "x") }
        while model.search == .idle { await Task.yield() }
        #expect(model.search == .loading)
        task.cancel()
    }

    @Test("докачалась: встаёт следующей, песню слушателя не сбивает; повторный тап играет её сразу")
    func downloadWalksStatesThenGoesNext() async throws {
        let states = ["downloading", "importing", "ready"]
        let counter = Counter()
        let transport = WaveStubTransport { req in
            if req.httpMethod == "POST" { return json(job("queued")) }
            let s = states[min(counter.next(), states.count - 1)]
            return json(job(s, song: s == "ready"))
        }
        let played = Played()
        let model = makeModel(transport, played: played)
        let t = try track()
        model.tap(t)
        #expect(model.rows[t.id] == .queued)
        model.tap(t)   // второй тап во время загрузки ничего не начинает
        await model.pollTasks[t.id]?.value
        #expect(model.rows[t.id] == .ready)
        #expect(played.next == ["nd-7"])
        #expect(played.songs.isEmpty)
        #expect(transport.requests.filter { $0.httpMethod == "POST" }.count == 1)
        let body = try #require(transport.requests.first?.httpBody)
        #expect(String(decoding: body, as: UTF8.self).contains(#""source":"yandex""#))

        model.tap(t)   // уже скачана: играет снова без сервера
        while played.songs.isEmpty { await Task.yield() }
        #expect(played.songs.map(\.id) == ["nd-7"] && played.songs.first?.inLibrary == false)
        #expect(played.next == ["nd-7"])
        #expect(transport.requests.filter { $0.httpMethod == "POST" }.count == 1)
    }

    @Test func songAlreadyInLibraryPlaysThroughWave() async throws {
        let played = Played()
        let model = makeModel(WaveStubTransport { _ in json(job("ready", song: true)) }, played: played)
        let t = try track()
        model.tap(t)
        await model.pollTasks[t.id]?.value
        #expect(model.rows[t.id] == nil)
        #expect(played.songs.first?.inLibrary == true)
    }

    @Test func serverFailureMarksRowAndRetryStartsAgain() async throws {
        let transport = WaveStubTransport { req in
            req.httpMethod == "POST" ? json(job("queued")) : json(job("failed", error: "загрузчик: boom"))
        }
        let played = Played()
        let model = makeModel(transport, played: played)
        let t = try track()
        model.tap(t)
        await model.pollTasks[t.id]?.value
        #expect(model.rows[t.id] == .failed)
        #expect(played.songs.isEmpty)
        model.tap(t)
        #expect(model.rows[t.id] == .queued)
        await model.pollTasks[t.id]?.value
        #expect(transport.requests.filter { $0.httpMethod == "POST" }.count == 2)
    }

    @Test func lostServerFailsAfterRetries() async throws {
        let transport = WaveStubTransport { req in
            if req.httpMethod == "POST" { return json(job("downloading")) }
            throw URLError(.timedOut)
        }
        let model = makeModel(transport, played: Played())
        let t = try track()
        model.tap(t)
        await model.pollTasks[t.id]?.value
        #expect(model.rows[t.id] == .failed)
        #expect(transport.requests.count == 1 + SongFetchModel.pollFailuresAllowed)
    }

    @Test func cancelStopsDownloadWithoutPlaying() async throws {
        let cancelled = Flag()
        let transport = WaveStubTransport { req in
            let path = req.url?.path ?? ""
            if path.hasSuffix("/cancel") { cancelled.set(); return json(job("cancelled")) }
            if req.httpMethod == "POST" { return json(job("queued")) }
            return json(job(cancelled.isSet ? "cancelled" : "downloading"))
        }
        let played = Played()
        let model = makeModel(transport, played: played)
        let t = try track()
        model.tap(t)
        while model.rows[t.id] != .downloading { await Task.yield() }
        await model.cancel(t)
        #expect(model.rows[t.id] == nil)
        await model.pollTasks[t.id]?.value
        #expect(model.rows[t.id] == nil)
        #expect(played.songs.isEmpty && played.next.isEmpty)
        #expect(cancelled.isSet)
    }

    @Test("отмена до ответа сервера: загрузка отменяется на нём, когда приходит номер")
    func cancelBeforeServerReplies() async throws {
        let gate = WaveGate()
        let cancelled = Flag()
        let transport = WaveStubTransport { req in
            if req.url?.path.hasSuffix("/cancel") == true { cancelled.set(); return json(job("cancelled")) }
            if req.httpMethod == "POST" { await gate.pass(); return json(job("queued")) }
            return json(job("ready", song: true))
        }
        let played = Played()
        let model = makeModel(transport, played: played)
        let t = try track()
        model.tap(t)
        await gate.arrived()
        await model.cancel(t)
        #expect(model.rows[t.id] == nil)

        gate.open()
        await model.pollTasks[t.id]?.value
        #expect(cancelled.isSet)
        #expect(model.rows[t.id] == nil)
        #expect(played.songs.isEmpty && played.next.isEmpty)
    }

    @Test("отменил и сразу нажал снова: прежний опрос не стирает новую загрузку")
    func tapAgainAfterCancel() async throws {
        let gate = WaveGate()
        let polls = Counter()
        let checked = Flag()   // после проверки сервер отпускает и сломанную отмену
        let transport = WaveStubTransport { req in
            if req.url?.path.hasSuffix("/cancel") == true { return json(job("cancelled")) }
            if req.httpMethod == "POST" { return json(job("queued")) }
            let isOld = polls.next() == 0
            await gate.pass()   // держит только первый опрос
            return json(job(isOld || checked.isSet ? "cancelled" : "downloading"))
        }
        let model = makeModel(transport, played: Played())
        let t = try track()
        model.tap(t)
        let old = model.pollTasks[t.id]
        await gate.arrived()
        await model.cancel(t)
        model.tap(t)
        while model.rows[t.id] != .downloading { await Task.yield() }

        gate.open()
        await old?.value

        #expect(model.rows[t.id] == .downloading)
        checked.set()
        await model.cancel(t)
        await model.pollTasks[t.id]?.value
    }

    @Test("отменил до ответа сервера и нажал снова: та же загрузка на сервере не отменяется")
    func tapAgainBeforeServerReplies() async throws {
        let gate = WaveGate()
        let cancelled = Flag()
        let transport = WaveStubTransport { req in
            if req.url?.path.hasSuffix("/cancel") == true { cancelled.set(); return json(job("cancelled")) }
            if req.httpMethod == "POST" { await gate.pass(); return json(job("queued")) }   // держит только первый
            return json(job("ready", song: true))
        }
        let model = makeModel(transport, played: Played())
        let t = try track()
        model.tap(t)
        let old = model.pollTasks[t.id]
        await gate.arrived()
        await model.cancel(t)
        model.tap(t)

        gate.open()
        await old?.value
        await model.pollTasks[t.id]?.value

        #expect(!cancelled.isSet)
        #expect(model.rows[t.id] == .ready)
    }

    @Test("нажал две подряд: следующей встаёт каждая, ни одна не теряется")
    func everyDownloadGoesNext() async throws {
        let other = try JSONDecoder().decode(CatalogTrack.self, from: Data(trackJSON.replacingOccurrences(of: #""id":"42""#, with: #""id":"43""#).utf8))
        let transport = WaveStubTransport { req in
            req.httpMethod == "POST" ? json(job("queued")) : json(job("ready", song: true))
        }
        let played = Played()
        let model = makeModel(transport, played: played)
        let first = try track()
        model.tap(first)
        model.tap(other)
        await model.pollTasks[first.id]?.value
        await model.pollTasks[other.id]?.value
        #expect(played.next.count == 2)
        #expect(played.songs.isEmpty)
        #expect(model.rows[first.id] == .ready && model.rows[other.id] == .ready)
    }
    @Test func realServerJobDecodes() throws {
        // Ответ живого сервера на готовую загрузку: Song с датами Navidrome (наносекунды) и пустыми replayGain/isrc.
        let job = try JSONDecoder.songFetch.decode(FetchJob.self, from: Data(realReadyJob.utf8))
        #expect(job.state == .ready && job.song?.title == "Burguesinha")
    }
}

nonisolated private let realReadyJob = #"{"id":"22551a60c3f9","source":"apple","trackId":"1628676707","state":"ready","song":{"id":"0ns7qHDGcgoprda5Uv0Li1","parent":"09U76rfPFL6BwY8ho49Lk1","isDir":false,"title":"Burguesinha","album":"América Brasil","artist":"Seu Jorge","track":3,"year":2007,"genre":"Samba","coverArt":"mf-0ns7qHDGcgoprda5Uv0Li1","size":37083750,"contentType":"audio/flac","suffix":"flac","duration":258,"bitRate":1064,"path":"Seu Jorge/América Brasil/01-03 - Burguesinha.flac","discNumber":1,"created":"2026-12-14T18:29:54.220528175Z","albumId":"09U76rfPFL6BwY8ho49Lk1","artistId":"3eKQmS5f4C8yhq5IQJwcnl","type":"music","bpm":0,"comment":"","sortName":"burguesinha","mediaType":"song","musicBrainzId":"","isrc":[],"genres":[{"name":"Samba"}],"replayGain":{},"channelCount":2,"samplingRate":44100,"bitDepth":16,"moods":[],"artists":[{"id":"3eKQmS5f4C8yhq5IQJwcnl","name":"Seu Jorge"}],"displayArtist":"Seu Jorge","albumArtists":[{"id":"3eKQmS5f4C8yhq5IQJwcnl","name":"Seu Jorge"}],"displayAlbumArtist":"Seu Jorge","contributors":[{"role":"composer","artist":{"id":"33ZCAGoBp3MLyJECoZN227","name":"Seu Jorge, Pretinho da Serrinha & Gabriel Moura"}}],"displayComposer":"Seu Jorge, Pretinho da Serrinha & Gabriel Moura","explicitStatus":"","groupings":[],"works":[],"movements":[]},"error":null}"#

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var n = -1
    func next() -> Int { lock.withLock { n += 1; return n } }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}
