// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation
import Observation

nonisolated enum ScrobblingConnectionState: Equatable, Sendable {
    case idle
    case validating
    case connected(username: String?)
    case failed(message: String)
}

@Observable
@MainActor
final class ListenBrainzSettingsViewModel {

    // MARK: - Recommendations state

    var snapshot: ListenBrainzSnapshot = ListenBrainzSnapshot(isEnabled: false, username: nil, validationStatus: .unknown)
    var usernameInput: String = ""
    var isProcessing: Bool = false
    var userFacingError: String?
    var usernameInputValidationError: String?

    // MARK: - Scrobbling state

    var scrobblingSnapshot: ScrobblingSnapshot = ScrobblingSnapshot(
        isEnabled: false,
        username: nil,
        serverRootURL: ListenBrainzService.defaultScrobblingServerURL,
        validationStatus: .unknown
    )
    var isScrobblingToggleOn: Bool = false
    var tokenInput: String = ""
    var serverURLInput: String = ListenBrainzService.defaultScrobblingServerURL
    var scrobblingConnectionState: ScrobblingConnectionState = .idle
    var isScrobblingProcessing: Bool = false

    private let service: ListenBrainzService

    init(service: ListenBrainzService) {
        self.service = service
    }

    // MARK: - Recommendations actions

    func refreshSnapshot() async {
        snapshot = await service.currentSnapshot()
    }

    func validateUsernameInputLocally() {
        guard !usernameInput.isEmpty else {
            usernameInputValidationError = nil
            return
        }
        // One rule, in one place: this field and the client used to carry their own copy of an
        // allowlist, and both refused names ListenBrainz is perfectly happy with.
        usernameInputValidationError = ListenBrainzUsername.isPlausible(usernameInput)
            ? nil
            : String(localized: "That doesn't look like a username — check for spaces or a slash.")
    }

    func connect() async {
        guard !isProcessing else { return }
        isProcessing = true
        userFacingError = nil
        defer { isProcessing = false }
        do {
            try await service.enable(username: usernameInput)
        } catch let error as ListenBrainzError {
            userFacingError = userFacingMessage(for: error)
        } catch {
            userFacingError = "An unexpected error occurred. Please try again."
        }
        snapshot = await service.currentSnapshot()
    }

    func disconnect() async {
        isProcessing = true
        defer { isProcessing = false }
        await service.disable()
        snapshot = await service.currentSnapshot()
    }

    func revalidate() async {
        guard !isProcessing else { return }
        isProcessing = true
        userFacingError = nil
        defer { isProcessing = false }
        do {
            try await service.revalidate()
        } catch let error as ListenBrainzError {
            userFacingError = userFacingMessage(for: error)
        } catch {
            userFacingError = "An unexpected error occurred. Please try again."
        }
        snapshot = await service.currentSnapshot()
    }

    func resetCredentials() async {
        isProcessing = true
        userFacingError = nil
        usernameInput = ""
        defer { isProcessing = false }
        await service.clearCredentials()
        snapshot = await service.currentSnapshot()
    }

    // MARK: - Scrobbling actions

    func refreshScrobblingSnapshot() async {
        let snap = await service.scrobblingSnapshot()
        scrobblingSnapshot = snap
        serverURLInput = snap.serverRootURL
        isScrobblingToggleOn = snap.isEnabled
        if let username = snap.username {
            scrobblingConnectionState = .connected(username: username)
            isScrobblingToggleOn = snap.isEnabled
        }
    }

    func toggleScrobbling(_ on: Bool) async {
        isScrobblingToggleOn = on
        if on {
            if case .connected = scrobblingConnectionState {
                await service.enableScrobbling()
                scrobblingSnapshot = await service.scrobblingSnapshot()
            }
            // else: form will appear — no UserDefaults write until validated
        } else {
            await service.disableScrobbling()
            scrobblingSnapshot = await service.scrobblingSnapshot()
        }
    }

    func validateScrobblingToken() async {
        guard !tokenInput.isEmpty, !isScrobblingProcessing else { return }
        isScrobblingProcessing = true
        scrobblingConnectionState = .validating
        defer { isScrobblingProcessing = false }

        let rawURL = serverURLInput.isEmpty ? ListenBrainzService.defaultScrobblingServerURL : serverURLInput
        let normalized = ListenBrainzService.normalizeServerURL(rawURL)
        guard let url = URL(string: normalized), url.scheme != nil else {
            scrobblingConnectionState = .failed(message: "Неверный адрес сервера. Нужен полный адрес, например https://api.listenbrainz.org")
            return
        }
        do {
            try await service.validateAndSaveScrobblingToken(tokenInput, rootURL: url)
            let snap = await service.scrobblingSnapshot()
            scrobblingSnapshot = snap
            scrobblingConnectionState = .connected(username: snap.username)
            tokenInput = ""
        } catch let error as ListenBrainzError {
            scrobblingConnectionState = .failed(message: userFacingScrobblingMessage(for: error))
        } catch {
            scrobblingConnectionState = .failed(message: "Что-то пошло не так. Попробуй ещё раз.")
        }
    }

    func startTokenReplacement() {
        scrobblingConnectionState = .idle
        tokenInput = ""
        isScrobblingToggleOn = true
    }

    func disableScrobbling() async {
        await service.disableScrobbling()
        scrobblingSnapshot = await service.scrobblingSnapshot()
        isScrobblingToggleOn = false
    }

    func resetScrobblingToken() async {
        isScrobblingProcessing = true
        defer { isScrobblingProcessing = false }
        await service.clearScrobblingToken()
        scrobblingSnapshot = await service.scrobblingSnapshot()
        scrobblingConnectionState = .idle
        tokenInput = ""
        serverURLInput = ListenBrainzService.defaultScrobblingServerURL
        isScrobblingToggleOn = false
    }

    // MARK: - Error mapping (recommendations)

    private func userFacingMessage(for error: ListenBrainzError) -> String {
        switch error {
        case .invalidUsername:
            return String(localized: "That doesn't look like a username — check for spaces or a slash.")
        case .userNotFound:
            return "На ListenBrainz нет пользователя с таким логином."
        case .rateLimited(let retryAfter):
            if let seconds = retryAfter {
                return String(localized: "Too many requests. Please wait \(Int(seconds)) seconds before trying again.")
            }
            return String(localized: "Too many requests. Please wait before trying again.")
        case .network:
            return "ListenBrainz недоступен. Проверь подключение и попробуй снова."
        case .unauthorized:
            return String(localized: "Authentication failed.")
        case .httpError(let code):
            return "ListenBrainz вернул неожиданную ошибку (\(code))."
        case .decoding:
            return "Не удалось разобрать ответ ListenBrainz."
        }
    }

    // MARK: - Error mapping (scrobbling)

    private func userFacingScrobblingMessage(for error: ListenBrainzError) -> String {
        switch error {
        case .unauthorized:
            return "Токен неверный или отозван. Проверь настройки аккаунта ListenBrainz."
        case .network:
            return "Сервер недоступен. Проверь подключение и адрес."
        case .rateLimited(let retryAfter):
            if let seconds = retryAfter {
                return String(localized: "Too many requests. Please wait \(Int(seconds)) seconds before trying again.")
            }
            return String(localized: "Too many requests. Please wait before trying again.")
        case .httpError(let code):
            return "Сервер вернул неожиданную ошибку (\(code))."
        case .decoding:
            return String(localized: "Unable to parse the server response.")
        default:
            return "Проверка не прошла. Проверь токен и адрес."
        }
    }
}
