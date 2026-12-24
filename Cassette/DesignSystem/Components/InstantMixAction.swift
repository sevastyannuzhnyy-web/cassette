// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import OSLog
import SwiftUI

/// «Волна от песни / альбома / исполнителя» in every menu; without a wave on the server it stays Instant Mix.
struct InstantMixLabel: View {
    let seed: InstantMixSeed
    @Environment(\.appContainer) private var container

    var body: some View {
        let hasWave = container?.waveModel.isAvailable == true
        Label {
            if hasWave { Text(verbatim: seed.waveTitle) } else { Text("Instant Mix") }
        } icon: {
            Image(systemName: hasWave ? "waveform" : "sparkles")
        }
    }
}

extension InstantMixSeed {
    var waveTitle: String {
        switch self {
        case .song: "Волна от песни"
        case .album: "Волна от альбома"
        case .artist: "Волна от исполнителя"
        }
    }
}

/// Starts the wave from a seed: its song plays at once, the wave follows. No wave on the server (or it does not
/// know the song) → a plain Instant Mix built by the server. `instantMixEmpty` is shown as a gentle info toast
/// (no similarity data yet), other failures as an error toast. Returns only once playback has started (or
/// failed): callers with a persistent button await it to drive a loading spinner.
@MainActor
func runInstantMix(from seed: InstantMixSeed, using container: AppContainer?, startingWith seedTrack: DisplayableSong? = nil) async {
    guard let container else { return }
    var starter = seedTrack
    if starter == nil {
        let head = container.playerState.queue.first?.id
        starter = await container.libraryService.starterTrack(for: seed)
        // Other music was put on while the first song was looked up: the late answer must not replace it.
        guard container.playerState.queue.first?.id == head else { return }
    }
    if let starter {
        switch await container.waveModel.playWave(from: starter) {
        case .handled: return
        case .songAlone: return await container.playerService.appendInstantMix(from: seed, behind: starter)
        case .noWave: break
        }
    }
    do {
        try await container.playerService.playInstantMix(from: seed, startingWith: starter)
    } catch CassetteError.instantMixEmpty {
        container.toastService.show(
            String(localized: "No similar tracks found for an Instant Mix yet."),
            style: .info,
            duration: 4.0
        )
    } catch {
        Logger.player.error("[INSTANT-MIX] failed: \(error.logText, privacy: .public)")
        container.toastService.showError(String(localized: "Couldn't start Instant Mix."))
    }
}

/// Fire-and-forget `runInstantMix` for menu items (the menu dismisses on tap, so there is no spam risk and no
/// need for a spinner). Persistent buttons should instead `await runInstantMix` behind their own loading state.
@MainActor
func startInstantMix(from seed: InstantMixSeed, using container: AppContainer?, startingWith seedTrack: DisplayableSong? = nil) {
    Task { await runInstantMix(from: seed, using: container, startingWith: seedTrack) }
}
