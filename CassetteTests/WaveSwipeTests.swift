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

    @Test("«Назад» как у кнопки: до трёх секунд предыдущий трек, после — сначала, на первом треке нечего")
    func backTarget() {
        #expect(WaveSwipe.back(isActive: true, hasPreviousTrack: true, position: 1) == .track)
        #expect(WaveSwipe.back(isActive: true, hasPreviousTrack: true, position: 3) == .restart)
        #expect(WaveSwipe.back(isActive: true, hasPreviousTrack: false, position: 10) == .restart)
        #expect(WaveSwipe.back(isActive: true, hasPreviousTrack: false, position: 1) == .none)
        #expect(WaveSwipe.back(isActive: false, hasPreviousTrack: true, position: 1) == .none)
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
}

@Suite("Wave course chips")
struct WaveCourseChipsTests {
    /// Ширины слов как у caption semibold 12 pt.
    func measure(_ text: String) -> CGFloat {
        ["Энергичнее": 74, "Спокойнее": 67, "Бодрее": 45][text] ?? 100
    }

    @Test("широкая плашка (Pro Max): полные слова")
    func wide() {
        #expect(WaveCourseChips.titles(width: 388, measure: measure) == WaveCourseChips.full)
    }

    @Test("узкая плашка (SE, mini, обычный iPhone): «Бодрее» вместо «Энергичнее», слова не режутся")
    func narrow() {
        for width: CGFloat in [323, 341, 350] {
            #expect(WaveCourseChips.titles(width: width, measure: measure) == WaveCourseChips.short)
        }
    }

    @Test("крупный шрифт: только стрелки")
    func huge() {
        #expect(WaveCourseChips.titles(width: 323, measure: { measure($0) * 2 }) == WaveCourseChips.iconsOnly)
    }
}
