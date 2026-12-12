// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation
import Testing
@testable import Cassette

// Пока плеер играет альбом, вкладка «Волна» писала крупно голову очереди волны, будто звучит она.
// Теперь шапка как в покое, а то, что звучит, в строке под ней.

@Suite("Wave headline while another source plays")
struct WaveHeadlineTests {

    @Test("волна готова, но играет не она: шапка как в покое, «Начнёт с …»")
    func playingElsewhereShowsIdleHead() {
        var data = WaveFixtures.playing
        data.isPlayingWave = false
        let head = WaveHeadline(data)
        #expect(head.title == "Волна")
        #expect(!head.showsTail)
        #expect(head.artist.hasPrefix("Начнёт с"))
    }

    @Test("волна играет: шапка — её песня")
    func playingWaveShowsTrack() {
        let data = WaveFixtures.playing
        let head = WaveHeadline(data)
        #expect(head.title == data.current?.title)
        #expect(head.showsTail)
    }

    @Test("песня с «Не нравится» не в «Начнёт с …» и не в счётчике очереди")
    func dislikedLeavesHeadAndCount() throws {
        var data = WaveFixtures.playing
        data.isPlayingWave = false
        let queue = try #require(data.state?.queue)
        let disliked = try #require(queue.first)
        data.hiddenIds = [disliked.id]
        let head = WaveHeadline(data)
        #expect(data.current?.id == queue[1].id)
        #expect(head.artist == "Начнёт с\u{00A0}" + WaveText.nextLine(queue[1]).replacingOccurrences(of: "-", with: "-\u{2060}"))
        #expect(head.meta == "В очереди \(queue.count - 1) \(WaveHeadline.songs(queue.count - 1))")
        #expect(!data.upNext.contains { $0.id == disliked.id })
    }

    @Test("курс не трогали: одна тихая строка «Начну с «Название» · Артист», без объяснений")
    func idleStartIsOneQuietLine() throws {
        let data = WaveFixtures.start
        let first = try #require(data.queue.first)
        let artist = first.artist.components(separatedBy: ", ").first ?? first.artist
        let expected = "Начну с «\(WavePicksText.clean(first.title))» · \(artist)"
        for maxLength in [nil, 90] as [Int?] {
            let say = WaveSay.make(data, isDragging: false, suggesting: false, maxLength: maxLength)
            #expect(say.quiet)
            #expect(say.words.map { $0.map(\.text).joined() }.joined(separator: " ") == expected)
        }
        // Тяга точки, ответ и подсказки по-прежнему полным блоком.
        #expect(!WaveSay.make(data, isDragging: false, suggesting: true).quiet)
        #expect(!WaveSay.make(WaveFixtures.playing, isDragging: false, suggesting: false).quiet)
    }

    @Test("строка старта: чистое название и первый артист")
    func startLineFormat() {
        let raw = WaveAPIFixtures.track("t1")
        let track = WaveTrack(id: "t2", title: "Is This Love (2018 Remaster)", artist: "Whitesnake, Chris Collier",
                              album: raw.album, albumId: raw.albumId, coverArt: nil, duration: 200, x: 0.5, y: 0.5,
                              energySource: .audiomuse, isNew: false, why: "")
        #expect(WaveSay.startLine(track) == "Начну с «Is This Love» · Whitesnake")
    }

    @Test("«Начну с …» до старта не называет песню с «Не нравится»")
    func dislikedLeavesStartLine() throws {
        var data = WaveFixtures.start
        let disliked = try #require(data.state?.queue.first)
        data.hiddenIds = [disliked.id]
        let say = WaveSay.make(data, isDragging: false, suggesting: false)
        let refs = say.words.flatMap { $0.compactMap(\.ref) }
        #expect(!refs.isEmpty)
        #expect(!refs.contains(disliked.id))
    }
}
