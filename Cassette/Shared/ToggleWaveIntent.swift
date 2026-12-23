// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import AppIntents

/// Что ответить, когда «Включить волну» снаружи не вышло: Siri скажет, Команды и кнопка «Действие» покажут.
nonisolated enum WaveIntentError: Error, Equatable, CustomLocalizedStringResourceConvertible {
    case noServer, password, offline, waveSilent, serverSilent, emptyLibrary, failed

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noServer: "Сначала войди на сервер"
        case .password: "Пароль от сервера сменился"
        case .offline: "Нет сети"
        case .waveSilent: "Сервер волны не отвечает"
        case .serverSilent: "Сервер не ответил"
        case .emptyLibrary: "Медиатека пустая"
        case .failed: "Не удалось включить песню"
        }
    }
}

#if os(iOS)
/// «Включить волну» из Пункта управления, кнопкой «Действие» и через Siri. Приложение не открывает.
struct ToggleWaveIntent: AudioPlaybackIntent {
    nonisolated static let title: LocalizedStringResource = "Включить волну"
    nonisolated static let description = IntentDescription("Если волна уже играет, ставит её на паузу и снимает с паузы.")

    func perform() async throws -> some IntentResult {
        try await NowPlayingBridge.performToggleWave?(self)
        return .result()
    }
}
#endif
