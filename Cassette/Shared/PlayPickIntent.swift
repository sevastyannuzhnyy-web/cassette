// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

#if os(iOS)
import AppIntents
import Foundation

/// Тап по строке виджета «Что включить?». Песню несёт целиком: пока виджет висел, подборка могла смениться,
/// а сыграть должна та, на которую нажали.
struct PlayPickIntent: AudioPlaybackIntent {
    nonisolated static let title: LocalizedStringResource = "Включить песню и волну от неё"
    nonisolated static let isDiscoverable = false

    /// `SharedPick` в JSON.
    @Parameter(title: "Песня")
    var song: String

    init() {}

    init(pick: SharedPick) {
        song = (try? JSONEncoder().encode(pick)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    func perform() async throws -> some IntentResult {
        if let pick = try? JSONDecoder().decode(SharedPick.self, from: Data(song.utf8)) {
            await NowPlayingBridge.performPlayPick?(pick)
        }
        return .result()
    }
}
#endif
