import Foundation
import Observation

/// Ввод нового пароля, когда сервер отверг сохранённый (AuthGate закрыт).
/// Блокировку входа Navidrome отличает от неверного пароля по своей истории неудач: при блокировке
/// не шлёт ничего, ждёт отсчёт и пробует сам, чтобы не продлевать её и не путать человека «неверным паролем».
@Observable
@MainActor
final class ReenterPasswordViewModel {
    enum Phase: Equatable {
        case editing
        case checking
        case wrongPassword
        /// Сервер закрыл вход до этого момента; по его концу проверка повторится сама.
        case locked(until: Date)
        case failed(String)
    }

    var password = ""
    private(set) var phase: Phase = .editing
    /// Отложенный повтор после блокировки; тесты ждут его.
    private(set) var retryTask: Task<Void, Never>?

    private let serverService: any ServerServiceProtocol
    private let gate: AuthGate
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (TimeInterval) async throws -> Void

    init(serverService: any ServerServiceProtocol,
         gate: AuthGate = .shared,
         now: @escaping @Sendable () -> Date = { .now },
         sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }) {
        self.serverService = serverService
        self.gate = gate
        self.now = now
        self.sleep = sleep
    }

    var canSave: Bool {
        guard !password.isEmpty else { return false }
        switch phase {
        case .checking, .locked: return false
        default: return true
        }
    }

    func save() async {
        retryTask?.cancel()
        retryTask = nil
        await attempt()
    }

    private func attempt() async {
        guard !password.isEmpty, let server = serverService.state.activeServer else { return }
        if waitOutLockout() { return }
        phase = .checking

        let headers: [String: String]
        do {
            headers = try await serverService.activeCredentials().customHeaders
            try await serverService.testConnection(url: server.baseURL, username: server.username,
                                                   password: password, customHeaders: headers)
        } catch ConnectionTestError.unauthorized {
            gate.noteFailedAttempt(now: now())
            if !waitOutLockout() { phase = .wrongPassword }
            return
        } catch {
            phase = .failed((error as? ConnectionTestError)?.errorDescription ?? error.localizedDescription)
            return
        }

        do {
            try await serverService.updateServer(id: server.id, displayName: server.displayName,
                                                 baseURL: server.baseURL, username: server.username,
                                                 password: password, customHeaders: headers)
            phase = .editing
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// Изменили пароль после ошибки: подпись ошибки больше не про него.
    func passwordEdited() {
        if phase == .wrongPassword { phase = .editing }
        if case .failed = phase { phase = .editing }
    }

    /// По истории неудач вход закрыт: отсчёт и повтор по его концу. true — ждём, слать сейчас нельзя.
    private func waitOutLockout() -> Bool {
        guard let remaining = gate.lockoutRemaining(now: now()) else { return false }
        phase = .locked(until: now().addingTimeInterval(remaining))
        let sleep = sleep
        retryTask = Task { [weak self] in
            do { try await sleep(remaining) } catch { return }
            await self?.attempt()
        }
        return true
    }
}
