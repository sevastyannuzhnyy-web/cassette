import Testing
import CoreGraphics
@testable import Cassette

@Suite("Wave swipe and phone column")
struct WaveSwipeTests {
    let width: CGFloat = 345

    @Test("отпускание: дальше порога листает в сторону пальца, недотянул — возврат")
    func distanceThreshold() {
        #expect(WaveSwipe.outcome(translation: -110, velocity: 0, width: width, canNext: true, canPrevious: true) == .next)
        #expect(WaveSwipe.outcome(translation: 110, velocity: 0, width: width, canNext: true, canPrevious: true) == .previous)
        #expect(WaveSwipe.outcome(translation: -60, velocity: -100, width: width, canNext: true, canPrevious: true) == .cancel)
        #expect(WaveSwipe.outcome(translation: 60, velocity: 100, width: width, canNext: true, canPrevious: true) == .cancel)
    }

    @Test("быстрый короткий бросок листает, бросок назад отменяет, дрожь пальца не листает")
    func fling() {
        #expect(WaveSwipe.outcome(translation: -40, velocity: -800, width: width, canNext: true, canPrevious: true) == .next)
        #expect(WaveSwipe.outcome(translation: 40, velocity: 800, width: width, canNext: true, canPrevious: true) == .previous)
        #expect(WaveSwipe.outcome(translation: -150, velocity: 700, width: width, canNext: true, canPrevious: true) == .cancel)
        #expect(WaveSwipe.outcome(translation: -8, velocity: -900, width: width, canNext: true, canPrevious: true) == .cancel)
    }

    @Test("нулевое первое смещение UIKit-пана не решает направление, следующее решает")
    func zeroFirstTranslation() {
        #expect(WaveSwipe.direction(.zero) == nil)
        #expect(WaveSwipe.direction(CGSize(width: -20, height: 0)) == true)
        #expect(WaveSwipe.direction(CGSize(width: 2, height: 20)) == false)
    }

    @Test("листать некуда: обложка возвращается")
    func noNeighbor() {
        #expect(WaveSwipe.outcome(translation: -200, velocity: -900, width: width, canNext: false, canPrevious: true) == .cancel)
        #expect(WaveSwipe.outcome(translation: 200, velocity: 900, width: width, canNext: true, canPrevious: false) == .cancel)
    }

    @Test("в пустую сторону резина: двигается меньше пальца и не дальше четверти обложки")
    func rubberBand() {
        #expect(WaveSwipe.offset(translation: -120, hasNext: true, hasPrevious: false, width: width) == -120)
        let pulled = WaveSwipe.offset(translation: 120, hasNext: true, hasPrevious: false, width: width)
        #expect(pulled > 0 && pulled < 60)
        let far = WaveSwipe.offset(translation: 5000, hasNext: true, hasPrevious: false, width: width)
        #expect(far < width * 0.25)
        #expect(WaveSwipe.offset(translation: -120, hasNext: false, hasPrevious: true, width: width) < 0)
    }

    @Test("жест наш только горизонтальный, с допуском до ~40°")
    func horizontalOnly() {
        #expect(WaveSwipe.isHorizontal(CGSize(width: 12, height: 3)))
        #expect(WaveSwipe.isHorizontal(CGSize(width: -12, height: 9)))
        #expect(!WaveSwipe.isHorizontal(CGSize(width: 6, height: 12)))
        #expect(!WaveSwipe.isHorizontal(CGSize(width: 0, height: -12)))
    }

    @Test("свайп назад есть, только когда есть прошлый трек")
    func swipeBack() {
        #expect(WaveSwipe.canSwipeBack(isActive: true, hasPreviousTrack: true))
        #expect(!WaveSwipe.canSwipeBack(isActive: true, hasPreviousTrack: false))
        #expect(!WaveSwipe.canSwipeBack(isActive: false, hasPreviousTrack: true))
    }

    @Test("сосед в покое за краем экрана и на широкой, и на узкой обложке")
    func neighborOffscreen() {
        for (cover, column) in [(CGFloat(345), CGFloat(345)), (220, 327)] {
            let step = WaveSwipe.step(cover: cover, column: column, margin: 24)
            // Левый край соседа от центра колонки не ближе правого края экрана.
            #expect(step - cover / 2 >= column / 2 + 24)
        }
    }

    // Высоты колонки под шапкой: текст и кнопки как на iPhone с длинным (2 строки) и коротким названием.
    let longInfo: CGFloat = 196
    let shortInfo: CGFloat = 137
    let controls: CGFloat = 110

    @Test("iPhone SE: обложка забирает всю высоту, которую не занял текст, дыры нет")
    func smallPhoneFills() {
        let plan = WavePhoneLayout.plan(height: 560, width: 327, info: longInfo, bottom: controls)
        #expect(plan.cover == 560 - 6 - 18 - 6 - longInfo - controls)
        #expect(plan.coverGap == 18 && plan.bottomGap == 6)
        let short = WavePhoneLayout.plan(height: 560, width: 327, info: shortInfo, bottom: controls)
        #expect(short.cover > plan.cover)
        #expect(short.cover + short.top + short.coverGap + shortInfo + short.bottomGap + controls == 560)
    }

    @Test("Pro Max: обложка во всю ширину, остаток поровну над обложкой, под ней и над прогрессом")
    func bigPhoneCapsAtWidth() {
        let plan = WavePhoneLayout.plan(height: 730, width: 392, info: shortInfo, bottom: controls)
        #expect(plan.cover == 392)
        #expect(abs((plan.coverGap - 18) - (plan.bottomGap - 6)) < 0.001)
        #expect(abs((plan.top - 6) - (plan.bottomGap - 6)) < 0.001 && plan.top > 6)
        #expect(abs(plan.top + plan.cover + plan.coverGap + shortInfo + plan.bottomGap + controls - 730) < 0.001)
    }

    @Test("крошечная высота: обложка не меньше минимума")
    func minimumCover() {
        #expect(WavePhoneLayout.plan(height: 300, width: 327, info: longInfo, bottom: controls).cover == WavePhoneLayout.minCover)
    }

    @Test("крупный шрифт: обложка ужимается ниже 160, чтобы низ колонки не уехал под плашку")
    func accessibilityCoverShrinks() {
        let height = 6 + 18 + 6 + longInfo + controls + 120
        let plan = WavePhoneLayout.plan(height: height, width: 327, info: longInfo, bottom: controls,
                                        minCover: WavePhoneLayout.accessibilityMinCover)
        #expect(plan.cover == 120)
        #expect(WavePhoneLayout.plan(height: 300, width: 327, info: longInfo, bottom: controls,
                                     minCover: WavePhoneLayout.accessibilityMinCover).cover
                == WavePhoneLayout.accessibilityMinCover)
    }

    @Test("крупный шрифт: текст во всю отведённую высоту не выталкивает кнопки за низ колонки")
    func infoRoomKeepsControls() {
        let minCover = WavePhoneLayout.accessibilityMinCover
        let room = WavePhoneLayout.infoRoom(height: 610, bottom: controls, minCover: minCover)
        let plan = WavePhoneLayout.plan(height: 610, width: 327, info: room, bottom: controls, minCover: minCover)
        #expect(plan.cover == minCover)
        #expect(plan.top + plan.cover + plan.coverGap + room + plan.bottomGap + controls == 610)
        #expect(WavePhoneLayout.infoRoom(height: 100, bottom: controls, minCover: minCover) == 0)
    }
}

@Suite("Wave course label")
struct WaveCourseTextTests {
    @Test("подпись курса с заглавной; при ошибке тот же курс: ошибку говорит экран, плашка её не повторяет")
    func label() {
        #expect(WaveCourseText.label(WaveFixtures.start) == "Как обычно")
        #expect(WaveCourseText.label(WaveFixtures.failed) == WaveCourseText.label(WaveFixtures.playing))
    }

    @Test("до включения сервер не ответил: не обещает «после загрузки», которой не будет")
    func blockedBeforeStart() {
        #expect(WaveCourseText.blocked(WaveScreenData(phase: .idle)) == "Загружаю…")
        #expect(WaveCourseText.blocked(WaveScreenData(phase: .idle, prepareFailed: true))
                == "Сервер не отвечает")
        #expect(WaveCourseText.blocked(WaveFixtures.start) == nil)
    }
}

@Suite("Phone player for any source")
struct PhonePlayerDataTests {
    let album = (1...4).map { WaveAPIFixtures.track("t\($0)").displayableSong }

    @Test("играет не волна: трек под индексом плеера, дальше всё после него, кнопки и свайп живые")
    func followsPlayerIndex() {
        let data = WaveScreenData.player(queue: album, currentIndex: 1, liked: true)
        #expect(!data.isWave)
        #expect(data.current?.id == "t2")
        #expect(data.upNext.map(\.id) == ["t3", "t4"])
        #expect(data.isReady && data.isPlayingWave && data.isCurrentLiked)
        #expect(data.failure == nil && !data.canNudge(.up))
        #expect(WaveHeadline(data).title == "Title t2")
    }

    @Test("волна остаётся волной: курс и «Не нравится» на месте")
    func waveIsWave() {
        #expect(WaveFixtures.playing.isWave)
    }

    @Test("пустая очередь или индекс за краем: трека нет, листать нечего")
    func emptyQueue() {
        for (queue, index) in [([DisplayableSong](), 0), (album, 4), (album, -1)] {
            let data = WaveScreenData.player(queue: queue, currentIndex: index, liked: false)
            #expect(data.current == nil && data.upNext.isEmpty && !data.isPlayingWave)
        }
    }

    @Test("обложка песни без coverArt — альбомная, без альбома — сама песня")
    func coverFallback() {
        func song(albumId: String?) -> DisplayableSong {
            DisplayableSong(id: "t1", title: "T", artist: "A", albumId: albumId, albumName: nil, artistId: nil,
                            genre: nil, duration: 100, trackNumber: nil, isDownloaded: false, coverArtId: nil,
                            audioFormat: nil, replayGainTrackGain: nil, replayGainTrackPeak: nil,
                            replayGainAlbumGain: nil, replayGainAlbumPeak: nil, replayGainBaseGain: nil,
                            replayGainFallbackGain: nil)
        }
        #expect(WaveTrack(song: song(albumId: "al-t1")).coverId == "al-t1")
        #expect(WaveTrack(song: song(albumId: nil)).coverId == "t1")
    }

    @Test("под шапкой iPhone только ошибка и подгрузка, «почему» не занимает места")
    func statusOnly() {
        #expect(WaveSay.phoneStatus(WaveFixtures.playing) == nil)
        #expect(WaveSay.phoneStatus(WaveFixtures.start) == nil)
        #expect(WaveSay.phoneStatus(WaveFixtures.failed)?.mark == .failure)
        #expect(WaveSay.phoneStatus(WaveFixtures.loading)?.mark == .spinner)
        #expect(WaveSay.phoneStatus(.player(queue: album, currentIndex: 0, liked: false)) == nil)
    }
}
