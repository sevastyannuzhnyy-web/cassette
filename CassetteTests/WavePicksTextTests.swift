import Foundation
import Testing
@testable import Cassette

@Suite("Wave picks text")
@MainActor
struct WavePicksTextTests {
    @Test("хвосты переизданий срезаются, другие записи (Live, Dub, версии, ремиксы) остаются")
    func cleanTitle() {
        #expect(WavePicksText.clean("War Pigs / Luke's Wall (2012 - Remaster)") == "War Pigs / Luke's Wall")
        #expect(WavePicksText.clean("The Very Last Day (1997 Remastered Version)") == "The Very Last Day")
        #expect(WavePicksText.clean("Paint It Black - Remastered 2009") == "Paint It Black")
        #expect(WavePicksText.clean("Song (Live)") == "Song (Live)")
        #expect(WavePicksText.clean("Song (Dub)") == "Song (Dub)")
        #expect(WavePicksText.clean("Song (12\" Version)") == "Song (12\" Version)")
        #expect(WavePicksText.clean("Strut (猫 シ Corp. Remix)") == "Strut (猫 シ Corp. Remix)")
        #expect(WavePicksText.clean("(Remastered)") == "(Remastered)")
        #expect(WavePicksText.clean("(Remaster)") == "(Remaster)")
    }

    @Test("подпись курса «от «…»»: чистое имя внутри кавычек, остальные подписи как есть")
    func courseLabel() {
        #expect(WavePicksText.course("от «War Pigs / Luke's Wall (2012 - Remaster)»") == "от «War Pigs / Luke's Wall»")
        #expect(WavePicksText.course("от «Song (Live)»") == "от «Song (Live)»")
        #expect(WavePicksText.course("от «(Remaster)»") == "от «(Remaster)»")
        #expect(WavePicksText.course("что-то злое для «зала (Remaster)»") == "что-то злое для «зала (Remaster)»")
        #expect(WavePicksText.course("как обычно") == "как обычно")
    }

    @Test("плашка курса и «Дальше» берут то же чистое имя")
    func plaqueUsesCleanTitle() {
        let raw = WaveAPIFixtures.track("t1")
        let next = WaveTrack(id: "t2", title: "Song (Live) [2009 Remaster]", artist: "A", album: raw.album, albumId: raw.albumId,
                             coverArt: nil, duration: 200, x: 0.5, y: 0.5, energySource: .audiomuse, isNew: false, why: "")
        let data = WaveScreenData(phase: .ready, isPlayingWave: true,
                                  pendingCourse: "от «War Pigs / Luke's Wall (2012 - Remaster)»", next: next)
        #expect(WaveCourseText.label(data) == "От «War Pigs / Luke's Wall»")
        #expect(WaveCourseText.next(data) == "Дальше: Song (Live) · A")
    }

    @Test("причина в строке подборки: длинное имя плейлиста режется внутри кавычек")
    func reasonPlaylistName() {
        #expect(WavePicksText.reason("Из «Replay 2026»", loved: false) == "Из «Replay 2026»")
        #expect(WavePicksText.reason("Из «Twelve chars»", loved: false) == "Из «Twelve chars»")
        #expect(WavePicksText.reason("Из «Вечерний джаз на кухне»", loved: false) == "Из «Вечерний дж…»")
        // Хвостовые пробелы и знаки перед многоточием срезаются.
        #expect(WavePicksText.reason("Из «Утро, кофе, джаз»", loved: true) == "Из «Утро, кофе…»")
        #expect(WavePicksText.reason("Из «Летний сет - 2025»", loved: false) == "Из «Летний сет…»")
    }

    @Test("причина «Любимое» у любимого не повторяет звезду, прочие причины как есть")
    func reasonLovedAndOthers() {
        #expect(WavePicksText.reason("Любимое", loved: true) == nil)
        #expect(WavePicksText.reason("Любимое", loved: false) == "Любимое")
        #expect(WavePicksText.reason("Давно не играло", loved: true) == "Давно не играло")
        #expect(WavePicksText.reason("Редко звучит", loved: false) == "Редко звучит")
        #expect(WavePicksText.reason("Из «»", loved: false) == "Из «»")
        #expect(WavePicksText.reason("", loved: false) == nil)
    }

    @Test("подзаголовок: день недели и время суток")
    func moment() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let monday19 = Date(timeIntervalSince1970: 1_796_670_000)
        #expect(WavePicksText.moment(monday19, calendar: calendar) == "Понедельник, вечер")
        #expect(WavePicksText.moment(monday19.addingTimeInterval(-12 * 3600), calendar: calendar) == "Понедельник, утро")
        #expect(WavePicksText.moment(monday19.addingTimeInterval(5 * 3600), calendar: calendar) == "Вторник, ночь")
    }
}
