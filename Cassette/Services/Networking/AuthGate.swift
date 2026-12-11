import Foundation
import os
import SwiftSonic

/// Сервер отверг пароль: все запросы к нему встают, пока не введён новый.
/// Navidrome после нескольких неудач за ~20 с закрывает вход, и тогда даже верный пароль получает тот же
/// код 40, что неверный. Поэтому первая же неудача стопорит всё, а блокировку видно только по своей истории.
nonisolated final class AuthGate: Sendable {
    static let shared = AuthGate()

    /// Столько неудач за окно — считаем, что сервер закрыл вход (у Navidrome 5 за 20 с, часть неудач мы не видим).
    let lockoutThreshold: Int
    /// Окно блокировки Navidrome (AuthWindowLength) плюс запас.
    let lockoutWindow: TimeInterval

    private struct State {
        var closed = false
        var revision = 0
        var rejections: [Date] = []
        var onClose: (@Sendable () -> Void)?
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    init(lockoutThreshold: Int = 3, lockoutWindow: TimeInterval = 21) {
        self.lockoutThreshold = lockoutThreshold
        self.lockoutWindow = lockoutWindow
    }

    var isClosed: Bool { state.withLock { $0.closed } }

    /// Растёт на каждом открытии: клиенты, собранные до него, со старым паролем.
    var revision: Int { state.withLock { $0.revision } }

    func setOnClose(_ handler: @escaping @Sendable () -> Void) {
        state.withLock { $0.onClose = handler }
    }

    /// Отказ авторизации на запросе клиента ревизии `revision`. Ответы старых клиентов, пришедшие после
    /// нового пароля, ворота не закрывают, но в историю неудач идут: сервер их тоже посчитал.
    func reject(revision: Int, now: Date = .now) {
        let handler: (@Sendable () -> Void)? = state.withLock { s in
            s.rejections.append(now)
            s.rejections.removeAll { now.timeIntervalSince($0) > lockoutWindow }
            guard revision == s.revision, !s.closed else { return nil }
            s.closed = true
            return s.onClose
        }
        handler?()
    }

    /// Неудачная проверка нового пароля: ворота и так закрыты, только история.
    func noteFailedAttempt(now: Date = .now) {
        state.withLock { s in
            s.rejections.append(now)
            s.rejections.removeAll { now.timeIntervalSince($0) > lockoutWindow }
        }
    }

    /// Сколько ещё ждать, если по истории неудач сервер сейчас закрыл вход; nil — пробовать можно.
    /// Окно Navidrome начинается не позже последней неудачи, так что «последняя + окно» не раньше его конца.
    func lockoutRemaining(now: Date = .now) -> TimeInterval? {
        state.withLock { s in
            let recent = s.rejections.filter { now.timeIntervalSince($0) < lockoutWindow }
            guard recent.count >= lockoutThreshold, let last = recent.max() else { return nil }
            let remaining = last.addingTimeInterval(lockoutWindow).timeIntervalSince(now)
            return remaining > 0 ? remaining : nil
        }
    }

    /// Отказ пережил перезапуск (ServerService помнит его): закрыто сразу, до первого запроса.
    func close() {
        let handler: (@Sendable () -> Void)? = state.withLock { s in
            guard !s.closed else { return nil }
            s.closed = true
            return s.onClose
        }
        handler?()
    }

    /// Новый пароль сохранён или выбран другой сервер. Новый пароль сервер принял, другой сервер считает
    /// свои неудачи: старая история к ним не относится.
    func reopen() {
        state.withLock { s in
            s.closed = false
            s.revision += 1
            s.rejections = []
        }
    }

    /// Ответ Subsonic «неверный логин или пароль» (40/41), JSON или XML. Тело читается, только если оно
    /// маленькое: обложка или песня отказом не бывает.
    static func isAuthFailure(_ data: Data) -> Bool {
        guard data.count < 4096, let text = String(data: data, encoding: .utf8) else { return false }
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let response = object["subsonic-response"] as? [String: Any] {
            guard response["status"] as? String == "failed",
                  let code = (response["error"] as? [String: Any])?["code"] as? Int else { return false }
            return code == 40 || code == 41
        }
        return text.contains("status=\"failed\"")
            && (text.contains("code=\"40\"") || text.contains("code=\"41\""))
    }
}

/// Транспорт клиента активного сервера: при закрытых воротах в сеть не ходит, отказ авторизации их закрывает.
nonisolated struct AuthGuardTransport: HTTPTransport, Sendable {
    let base: any HTTPTransport
    let gate: AuthGate
    /// Ревизия ворот, при которой собран клиент (с каким паролем он ходит).
    let revision: Int

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard !gate.isClosed, gate.revision == revision else { throw CassetteError.credentialsRejected }
        let (data, response) = try await base.data(for: request)
        if response.statusCode == 200, AuthGate.isAuthFailure(data) {
            gate.reject(revision: revision)
        }
        return (data, response)
    }
}
