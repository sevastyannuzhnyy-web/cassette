// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

#if os(iOS)
import ImageIO
import UIKit
import WidgetKit

struct PicksEntry: TimelineEntry {
    struct Row: Identifiable {
        let pick: SharedPick
        let cover: UIImage?
        var id: String { pick.id }
    }

    let date: Date
    /// Пусто — подборки нет: не вошли в сервер или виджет ещё ни разу не наполняли.
    var rows: [Row] = []
    var isStale = false
    var hasMore = false
    /// Песня, которая сейчас звучит; на паузе nil.
    var playingId: String?
    var isWavePlaying = false

    static func sample(at date: Date) -> PicksEntry {
        let rows = (1...SharedPicks.rowCount).map {
            Row(pick: SharedPick(id: "\($0)", title: "Название песни", shownTitle: "Название песни", artist: "Исполнитель",
                                 album: "", albumID: "", coverArtFilename: nil, duration: 0, loved: $0 == 1), cover: nil)
        }
        return PicksEntry(date: date, rows: rows, hasMore: true)
    }
}

struct PicksProvider: TimelineProvider {
    func placeholder(in context: Context) -> PicksEntry { .sample(at: Date()) }

    func getSnapshot(in context: Context, completion: @escaping (PicksEntry) -> Void) {
        let now = Date()
        let entry = entries(at: [now], of: SharedPicks.load())[0]
        completion(context.isPreview && (entry.rows.isEmpty || entry.isStale) ? .sample(at: now) : entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PicksEntry>) -> Void) {
        let picks = SharedPicks.load()
        let now = Date()
        let dates = SharedPicks.timelineDates(from: now, builtAt: picks?.builtAt) + [nowPlaying()?.stopDate(after: now)].compactMap { $0 }
        completion(Timeline(entries: entries(at: dates.sorted(), of: picks), policy: .atEnd))
    }

    private func entries(at dates: [Date], of picks: SharedPicks?) -> [PicksEntry] {
        guard let picks else { return dates.map { PicksEntry(date: $0) } }
        let rows = picks.rows(page: SharedPicks.page()).map { PicksEntry.Row(pick: $0, cover: cover($0.coverArtFilename)) }
        let defaults = SharedStorage.defaults
        let playing = nowPlaying()
        return dates.map {
            PicksEntry(date: $0, rows: rows, isStale: picks.isStale(at: $0), hasMore: picks.hasMore,
                       playingId: playing?.isPlaying(at: $0) == true ? playing?.track?.id : nil,
                       isWavePlaying: defaults.bool(forKey: SharedStorageKey.isWavePlaying.rawValue))
        }
    }

    private func nowPlaying() -> SharedNowPlayingState? {
        SharedStorage.defaults.data(forKey: SharedStorageKey.nowPlayingState.rawValue)
            .flatMap { try? JSONDecoder().decode(SharedNowPlayingState.self, from: $0) }
    }

    /// Сразу маленькой: файл 600 px, а памяти у расширения 30 МБ на все записи таймлайна.
    private func cover(_ filename: String?) -> UIImage? {
        guard let url = filename.flatMap({ SharedStorage.coverArtCacheDirectory?.appendingPathComponent($0) }),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 96] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options).map { UIImage(cgImage: $0) }
    }
}
#endif
