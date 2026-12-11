import Testing
import Foundation
import SwiftSonic
@testable import Cassette

// MARK: - Fakes

/// Сервер, который на всё отвечает одним телом; считает, сколько запросов до него дошло.
private final class CountingTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    let body: Data

    init(body: Data) { self.body = body }

    var calls: Int { lock.withLock { count } }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.withLock { count += 1 }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        return (body, response)
    }
}

private let wrongPasswordJSON = Data(#"{"subsonic-response":{"status":"failed","version":"1.16.1","type":"navidrome","error":{"code":40,"message":"Wrong username or password"}}}"#.utf8)
private let okJSON = Data(#"{"subsonic-response":{"status":"ok","version":"1.16.1","type":"navidrome"}}"#.utf8)

private func client(_ base: CountingTransport, gate: AuthGate) -> SwiftSonicClient {
    SwiftSonicClient(
        configuration: ServerConfiguration(serverURL: URL(string: "https://music.example.com")!, username: "u", password: "old"),
        transport: AuthGuardTransport(base: base, gate: gate, revision: gate.revision),
        retryPolicy: .none
    )
}

// MARK: - Gate

@Suite("AuthGate — отвергнутый пароль останавливает запросы")
struct AuthGateTests {

    @Test("узнаёт отказ 40/41 в JSON и XML, остальное не трогает")
    func detectsAuthFailure() {
        #expect(AuthGate.isAuthFailure(wrongPasswordJSON))
        #expect(AuthGate.isAuthFailure(Data(#"<subsonic-response status="failed" version="1.16.1"><error code="40" message="Wrong username or password"/></subsonic-response>"#.utf8)))
        #expect(!AuthGate.isAuthFailure(okJSON))
        #expect(!AuthGate.isAuthFailure(Data(#"{"subsonic-response":{"status":"failed","error":{"code":70,"message":"Not found"}}}"#.utf8)))
        #expect(!AuthGate.isAuthFailure(Data([0xFF, 0xD8, 0xFF, 0xE0])))
    }

    @Test("после первого отказа ни один запрос не уходит в сеть, лист зовётся один раз")
    func firstRejectionStopsEverything() async throws {
        let gate = AuthGate()
        let closes = Counter()
        gate.setOnClose { closes.increment() }
        let base = CountingTransport(body: wrongPasswordJSON)
        let c = client(base, gate: gate)

        await #expect(throws: SwiftSonicError.self) { try await c.ping() }
        for _ in 0..<20 {
            await #expect(throws: CassetteError.self) { try await c.getAlbumList2(type: .newest) }
        }

        #expect(base.calls == 1)
        #expect(gate.isClosed)
        #expect(closes.value == 1)
    }

    @Test("после нового пароля старый клиент в сеть не ходит, а его запоздалый отказ ворота не закрывает")
    func staleClientAfterReopen() async throws {
        let gate = AuthGate()
        let stale = CountingTransport(body: wrongPasswordJSON)
        let old = client(stale, gate: gate)
        let oldRevision = gate.revision

        gate.reject(revision: oldRevision)
        gate.reopen()
        #expect(!gate.isClosed)

        await #expect(throws: CassetteError.self) { try await old.ping() }
        #expect(stale.calls == 0)

        gate.reject(revision: oldRevision)
        #expect(!gate.isClosed)

        let fresh = CountingTransport(body: okJSON)
        try await client(fresh, gate: gate).ping()
        #expect(fresh.calls == 1)
    }

    @Test("блокировку видно по истории неудач: три за окно — ждать до последней + окно")
    func lockoutFromHistory() {
        let gate = AuthGate(lockoutThreshold: 3, lockoutWindow: 21)
        let t0 = Date(timeIntervalSince1970: 1_000)
        gate.reject(revision: gate.revision, now: t0)
        gate.noteFailedAttempt(now: t0.addingTimeInterval(1))
        #expect(gate.lockoutRemaining(now: t0.addingTimeInterval(2)) == nil)

        gate.noteFailedAttempt(now: t0.addingTimeInterval(2))
        #expect(gate.lockoutRemaining(now: t0.addingTimeInterval(2)) == 21)
        #expect(gate.lockoutRemaining(now: t0.addingTimeInterval(13)) == 10)
        #expect(gate.lockoutRemaining(now: t0.addingTimeInterval(23)) == nil)
    }

    @Test("новый пароль или другой сервер: старая история неудач не считается блокировкой")
    func reopenForgetsHistory() {
        let gate = AuthGate(lockoutThreshold: 3, lockoutWindow: 21)
        let t0 = Date(timeIntervalSince1970: 1_000)
        for i in 0..<3 { gate.noteFailedAttempt(now: t0.addingTimeInterval(Double(i))) }
        #expect(gate.lockoutRemaining(now: t0.addingTimeInterval(3)) != nil)
        gate.reopen()
        #expect(gate.lockoutRemaining(now: t0.addingTimeInterval(3)) == nil)
    }

    @Test("отказ, запомненный до перезапуска, закрывает ворота до первого запроса")
    func closeWithoutRequest() async throws {
        let gate = AuthGate()
        let closes = Counter()
        gate.setOnClose { closes.increment() }
        gate.close()
        gate.close()
        let base = CountingTransport(body: okJSON)
        await #expect(throws: CassetteError.self) { try await client(base, gate: gate).ping() }
        #expect(base.calls == 0)
        #expect(closes.value == 1)
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func increment() { lock.withLock { count += 1 } }
}

// MARK: - Ввод нового пароля

@MainActor
private final class PasswordServerStub: ServerServiceProtocol {
    let state = ServerState()
    /// Ответы проверки по порядку: nil — пароль принят.
    var testResults: [ConnectionTestError?] = []
    private(set) var tested: [String] = []
    private(set) var saved: [String] = []

    func testConnection(url: String, username: String, password: String, customHeaders: [String: String]) async throws {
        tested.append(password)
        if let error = testResults.isEmpty ? nil : testResults.removeFirst() { throw error }
    }

    func updateServer(id: UUID, displayName: String, baseURL: String, username: String, password: String, customHeaders: [String: String]) async throws {
        saved.append(password)
    }

    func activeCredentials() async throws -> ServerCredentials { ServerCredentials(password: "old", customHeaders: [:]) }
    func makeSwiftSonicClient() async throws -> SwiftSonicClient { throw CassetteError.notImplemented }
    func testConnection() async throws {}
    func addServer(displayName: String, baseURL: String, username: String, password: String, customHeaders: [String: String]) async throws {}
    func setAudioMuseConfig(serverId: UUID, urlString: String?, token: String?) async throws {}
    func loadPersistedState() async {}
    func removeServer(id: UUID) async throws {}
    func setActiveServer(id: UUID) async throws {}
    func updateCustomHeaders(_ headers: [String: String], forServer id: UUID) async throws {}
    func setMusicFolderScope(serverId: UUID, folderId: String?) async throws {}
    func setHiddenPlaylistKinds(serverId: UUID, kinds: Set<PlaylistKind>) async throws {}
    func setPlaylistKindHidden(serverId: UUID, kind: PlaylistKind, isHidden: Bool) async throws {}
}

@Suite("ReenterPasswordViewModel — новый пароль, неверный пароль, блокировка")
@MainActor
struct ReenterPasswordViewModelTests {

    private func makeStub() throws -> PasswordServerStub {
        let stub = PasswordServerStub()
        let config = ServerConfig(id: UUID(), displayName: "music", baseURL: "https://music.example.com",
                                  username: "seva", isActive: true)
        stub.state.activeServer = ServerSnapshot(from: config)
        return stub
    }

    @Test("верный пароль: проверка и сохранение, без лишних запросов")
    func savesNewPassword() async throws {
        let stub = try makeStub()
        let vm = ReenterPasswordViewModel(serverService: stub, gate: AuthGate())
        vm.password = "new"
        await vm.save()
        #expect(stub.tested == ["new"])
        #expect(stub.saved == ["new"])
        #expect(vm.phase == .editing)
    }

    @Test("неверный пароль: так и сказано, не сохранено")
    func wrongPassword() async throws {
        let stub = try makeStub()
        stub.testResults = [.unauthorized]
        let vm = ReenterPasswordViewModel(serverService: stub, gate: AuthGate())
        vm.password = "typo"
        await vm.save()
        #expect(vm.phase == .wrongPassword)
        #expect(stub.saved.isEmpty)
    }

    @Test("вход закрыт по истории: на сервер ничего, отсчёт, по его концу проверка сама")
    func lockoutWaitsAndRetries() async throws {
        let stub = try makeStub()
        let gate = AuthGate(lockoutThreshold: 3, lockoutWindow: 21)
        let clock = TestClock(Date(timeIntervalSince1970: 5_000))
        for _ in 0..<5 { gate.reject(revision: gate.revision, now: clock.now) }
        let vm = ReenterPasswordViewModel(serverService: stub, gate: gate, now: { clock.now },
                                          sleep: { clock.advance($0) })
        vm.password = "new"

        await vm.save()
        #expect(vm.phase == .locked(until: clock.now.addingTimeInterval(21)))
        #expect(stub.tested.isEmpty)

        await vm.retryTask?.value
        #expect(stub.tested == ["new"])
        #expect(stub.saved == ["new"])
    }

    @Test("отказ, после которого история говорит о блокировке: отсчёт, а не «неверный пароль»")
    func rejectionThatHitsLockout() async throws {
        let stub = try makeStub()
        stub.testResults = [.unauthorized]
        let gate = AuthGate(lockoutThreshold: 3, lockoutWindow: 21)
        let clock = TestClock(Date(timeIntervalSince1970: 5_000))
        gate.reject(revision: gate.revision, now: clock.now)
        gate.noteFailedAttempt(now: clock.now)
        let vm = ReenterPasswordViewModel(serverService: stub, gate: gate, now: { clock.now },
                                          sleep: { clock.advance($0) })
        vm.password = "new"

        await vm.save()
        guard case .locked = vm.phase else { Issue.record("ждали блокировку, а \(vm.phase)"); return }
        await vm.retryTask?.value
        #expect(stub.tested == ["new", "new"])
        #expect(stub.saved == ["new"])
    }
}

private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date
    init(_ start: Date) { current = start }
    var now: Date { lock.withLock { current } }
    func advance(_ seconds: TimeInterval) { lock.withLock { current = current.addingTimeInterval(seconds) } }
}
