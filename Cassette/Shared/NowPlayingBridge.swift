// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation

/// Closure wired by AppContainer.init so PlayPauseIntent can invoke the player
/// without importing AppContainer into the widget extension compile scope.
nonisolated enum NowPlayingBridge {
    nonisolated(unsafe) static var performTogglePlayPause: (@Sendable () async -> Void)?
    /// Тап по песне в виджете «Что включить?»; ставит CassetteApp.init.
    nonisolated(unsafe) static var performPlayPick: (@Sendable (SharedPick) async -> Void)?
    #if os(iOS)
    /// «Включить волну» снаружи; ставит CassetteApp.init.
    nonisolated(unsafe) static var performToggleWave: (@Sendable (ToggleWaveIntent) async throws -> Void)?
    #endif
}
