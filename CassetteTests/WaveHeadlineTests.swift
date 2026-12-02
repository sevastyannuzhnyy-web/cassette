// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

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
}
