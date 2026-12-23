// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

/// «Таймер сна» inside the player's «…» menu; the title itself says how long is left.
struct SleepTimerMenu: View {
    let playerState: PlayerState
    let container: AppContainer?
    var showsIcon = true

    var body: some View {
        TimelineView(.everyMinute) { _ in
            Menu {
                ForEach([15, 30, 45, 60], id: \.self) { minutes in
                    Button { set(.at(.now.addingTimeInterval(Double(minutes) * 60))) } label: {
                        Text(verbatim: "\(minutes) минут")
                    }
                }
                if !playerState.isLiveStream {
                    Button { set(.endOfTrack) } label: { Text(verbatim: "Конец песни") }
                }
                if playerState.sleepTimer != nil {
                    Divider()
                    Button(role: .destructive) { set(nil) } label: { Text(verbatim: "Выключить") }
                }
            } label: {
                let title = Self.title(playerState.sleepTimer, at: .now)
                if showsIcon {
                    Label { Text(verbatim: title) } icon: { Image(systemName: "moon.zzz") }
                } else {
                    Text(verbatim: title)
                }
            }
            .menuOrder(.fixed)
        }
    }

    private func set(_ timer: SleepTimer?) {
        Task { await container?.playerService.setSleepTimer(timer) }
    }

    nonisolated static func title(_ timer: SleepTimer?, at now: Date) -> String {
        switch timer {
        case .at(let date): "Таймер сна: \(max(1, Int((date.timeIntervalSince(now) / 60).rounded(.up)))) мин"
        case .endOfTrack: "Таймер сна: конец песни"
        case nil: "Таймер сна"
        }
    }
}
