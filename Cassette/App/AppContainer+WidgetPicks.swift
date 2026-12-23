// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

#if os(iOS)
import Foundation
import Observation
import OSLog
import UIKit

/// Виджет «Что включить?»: подборка уходит в app group, тап по строке включает песню и волну от неё, без волны на сервере остальные из подборки.
extension AppContainer {
    /// Тот же выбор, что у строки на экране «Что включить?». Не включилось — плеер остаётся как был,
    /// и виджет ничего не пишет.
    func playWidgetPick(_ song: SharedPick) async {
        await PlaybackCommandOrigin.$current.withValue(.intent) {
            if waveModel.isPlayingWave, waveModel.current?.id == song.id {
                if playerState.playbackState != .playing { await playerService.resume() }
            } else if let pick = waveModel.picks.first(where: { $0.id == song.id }) {
                if waveModel.picksFallback != nil {
                    await waveModel.playFromDevice(pick)
                } else {
                    await waveModel.play(pick: pick)
                }
            } else if waveModel.isAbsent {
                do {
                    try await waveModel.playFromLibrary(startingWith: song.displayableSong)
                } catch {
                    Logger.widget.error("Widget pick failed: \(error.logText, privacy: .public)")
                }
            } else {
                await waveModel.play(song: song.displayableSong)
            }
        }
    }

    // MARK: - Подборка

    /// Открыли приложение. Экран подборки грузит свою сам, тогда виджет берёт её через `watchWidgetPicks`.
    /// Не при запуске от тапа по виджету: там тройка обязана остаться на месте.
    func refreshWidgetPicksOnOpen() async {
        guard UIApplication.shared.applicationState != .background else { return }
        if let stored = SharedPicks.load(), stored.serverKey == serverState.activeServer?.widgetPicksKey,
           Date().timeIntervalSince(stored.builtAt) < WaveModel.picksStaleAfter { return }
        await refreshWidgetPicks()
    }

    /// Мимо `waveModel.loadPicks`: неудача в фоне не должна менять экран и показывать тост.
    func refreshWidgetPicks() async {
        guard let serverKey = serverState.activeServer?.widgetPicksKey, waveModel.picksPhase != .loading else { return }
        do {
            let picks = try await waveModel.widgetPicks()
            await widgetSyncService.savePicks(picks.map(SharedPick.init(pick:)), serverKey: serverKey)
        } catch {
            Logger.widget.error("Widget picks refresh failed: \(WaveLog.describe(error), privacy: .public)")
        }
    }

    // MARK: - Слежение

    nonisolated struct WidgetPicksState: Equatable {
        var serverKey: String?
        var revision = 0
        var hidden: Set<String> = []
        var isWavePlaying = false
    }

    private var widgetPicksState: WidgetPicksState {
        WidgetPicksState(serverKey: serverState.activeServer?.widgetPicksKey, revision: waveModel.picksRevision,
                         hidden: waveModel.waveHiddenIds, isWavePlaying: waveModel.isPlayingWave)
    }

    /// Зовётся один раз, когда активный сервер уже известен: иначе подборка стёрлась бы на каждом старте.
    func watchWidgetPicks(after last: WidgetPicksState? = nil) {
        let state = widgetPicksState
        withObservationTracking { _ = widgetPicksState } onChange: { [weak self] in
            // Срабатывает внутри записи, до нового значения: читать на следующем ходу.
            Task { @MainActor [weak self] in self?.watchWidgetPicks(after: state) }
        }
        guard state != last else { return }
        let picks = waveModel.picks.map(SharedPick.init(pick:))
        Task {
            if last?.isWavePlaying != state.isWavePlaying { await widgetSyncService.onWavePlayingChanged(state.isWavePlaying) }
            if last?.serverKey != state.serverKey { await widgetSyncService.clearPicks(unlessFrom: state.serverKey) }
            if last?.hidden != state.hidden { await widgetSyncService.hidePicks(state.hidden) }
            // «Вернуть» после «Не в волну»: песня возвращается и в виджет.
            let isRestored = !(last?.hidden ?? []).isSubset(of: state.hidden)
            if let key = state.serverKey, isRestored || state.revision != last?.revision ?? 0 {
                await widgetSyncService.savePicks(picks, serverKey: key)
            } else if let last, last.serverKey != state.serverKey {
                await refreshWidgetPicks()
            }
        }
    }
}
#endif
