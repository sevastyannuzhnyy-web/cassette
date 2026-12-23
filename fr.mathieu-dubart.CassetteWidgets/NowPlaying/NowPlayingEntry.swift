// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

#if os(iOS)
import SwiftUI
import UIKit
import WidgetKit

nonisolated struct NowPlayingEntry: TimelineEntry {
    let date: Date
    let track: SharedTrackInfo?
    let isPlaying: Bool
    let coverImage: UIImage?
    let dominantColor: Color

    static var placeholder: NowPlayingEntry {
        NowPlayingEntry(
            date: Date(),
            track: SharedTrackInfo(id: "preview", title: "Название песни", artist: "Исполнитель", albumID: nil, coverArtFilename: nil),
            isPlaying: true,
            coverImage: nil,
            dominantColor: Color("CassetteAccent")
        )
    }

    static var empty: NowPlayingEntry {
        NowPlayingEntry(date: Date(), track: nil, isPlaying: false, coverImage: nil, dominantColor: Color("CassetteAccent"))
    }
}

struct NowPlayingProvider: TimelineProvider {
    func placeholder(in context: Context) -> NowPlayingEntry { .placeholder }

    func getSnapshot(in context: Context, completion: @escaping (NowPlayingEntry) -> Void) {
        completion(makeEntries()[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NowPlayingEntry>) -> Void) {
        let nextUpdate = Date().addingTimeInterval(15 * 60)
        completion(Timeline(entries: makeEntries(), policy: .after(nextUpdate)))
    }

    /// Now, and the moment the song must be over: a killed app would otherwise «play» forever.
    private func makeEntries() -> [NowPlayingEntry] {
        guard let data = SharedStorage.defaults.data(forKey: SharedStorageKey.nowPlayingState.rawValue),
              let state = try? JSONDecoder().decode(SharedNowPlayingState.self, from: data) else {
            return [.empty]
        }

        let coverArtId = state.track?.coverArtFilename?.replacingOccurrences(of: ".jpg", with: "")
        let dominantColor = SharedWidgetData.dominantColor(forCoverArtId: coverArtId)
        let coverImage = coverArtId.flatMap { SharedWidgetData.image(forCoverArtId: $0) }

        let now = Date()
        return ([now] + [state.stopDate(after: now)].compactMap { $0 }).map { date in
            NowPlayingEntry(
                date: date,
                track: state.track,
                isPlaying: state.isPlaying(at: date),
                coverImage: coverImage,
                dominantColor: dominantColor
            )
        }
    }
}
#endif
