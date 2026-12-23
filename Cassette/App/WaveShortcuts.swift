// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

#if os(iOS)
import AppIntents

extension ToggleWaveIntent: ForegroundContinuableIntent {
    /// Мост из `CassetteApp.init`.
    static func perform(_ intent: ToggleWaveIntent) async throws {
        try await intent.runWave(onlyStarts: false)
    }
}

/// «Включи волну» словами и ярлыком: играющую не трогает. Переключатель остаётся кнопке Пункта управления.
struct StartWaveIntent: AudioPlaybackIntent, ForegroundContinuableIntent {
    nonisolated static let title: LocalizedStringResource = "Включить волну"

    func perform() async throws -> some IntentResult {
        try await runWave(onlyStarts: true)
        return .result()
    }
}

private extension ForegroundContinuableIntent {
    /// Процесс мог подняться без окна. Нет сервера: открывает приложение на входе.
    func runWave(onlyStarts: Bool) async throws {
        guard let container = await AppContainer.launched() else { throw WaveIntentError.failed }
        await AppContainer.sessionRestored()
        do {
            try await PlaybackCommandOrigin.$current.withValue(.intent) {
                try await container.waveModel.toggleFromOutside(
                    isOnline: container.serverState.isOnline, onlyStarts: onlyStarts)
            }
        } catch WaveIntentError.noServer {
            throw needsToContinueInForegroundError(IntentDialog(WaveIntentError.noServer.localizedStringResource))
        }
    }
}

/// Звезда играющей песне. Повторный вызов её не снимает: вслух просят поставить.
struct LikeSongIntent: AppIntent {
    nonisolated static let title: LocalizedStringResource = "Добавить песню в любимое"
    nonisolated static let description = IntentDescription("Ставит звезду песне, которая сейчас играет.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let container = await AppContainer.launched() else { throw LikeSongError.failed }
        await AppContainer.sessionRestored()
        let title = try await container.likeCurrentSong()
        return .result(dialog: "«\(title)» в любимом")
    }
}

nonisolated enum LikeSongError: Error, Equatable, CustomLocalizedStringResourceConvertible {
    case nothingPlays, failed

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .nothingPlays: "Сейчас ничего не играет"
        case .failed: "Не удалось добавить в любимое"
        }
    }
}

extension AppContainer {
    /// Название песни, которая теперь в любимом.
    func likeCurrentSong() async throws -> String {
        guard let song = playerState.currentTrack, !playerState.isLiveStream else { throw LikeSongError.nothingPlays }
        if !waveModel.isLiked(songId: song.id) {
            // Волне ещё уходит «понравилось»; не дошло, но звезда стоит — песня в любимом.
            _ = waveModel.isPlayingWave ? await waveModel.toggleLike() : await waveModel.toggleLike(songId: song.id)
            guard waveModel.isLiked(songId: song.id) else { throw LikeSongError.failed }
        }
        return song.title
    }
}

/// Английские фразы для Siri на английском: русскую речь она не распознаёт.
struct MoozigShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartWaveIntent(), phrases: [
            "Включи волну в \(.applicationName)",
            "Поставь волну в \(.applicationName)",
            "Включить волну в \(.applicationName)",
            "Start my wave in \(.applicationName)",
            "Turn on the wave in \(.applicationName)",
        ], shortTitle: "Включить волну", systemImageName: "waveform")
        AppShortcut(intent: LikeSongIntent(), phrases: [
            "Добавь песню в любимое в \(.applicationName)",
            "Лайкни песню в \(.applicationName)",
            "Like this song in \(.applicationName)",
        ], shortTitle: "В любимое", systemImageName: "star")
    }
}
#endif
