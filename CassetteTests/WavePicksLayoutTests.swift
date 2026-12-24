import CoreGraphics
import Testing
@testable import Cassette

/// «Что включить?» на Mac и iPad: форма экрана по ширине и куда ведёт капсула плеера.
@Suite("Широкая подборка: раскладка и капсула")
struct WavePicksLayoutTests {

    @Test("карта 400, на узком сжимается до 300; дальше — колонка iPhone", arguments: [
        (1400, WavePicksLayout.duo(map: 400)),
        (880, .duo(map: 400)),
        (860, .duo(map: 380)),
        (780, .duo(map: 300)),
        (779, .phone),
        (507, .phone),
    ] as [(CGFloat, WavePicksLayout)])
    func fitting(width: CGFloat, expected: WavePicksLayout) {
        #expect(WavePicksLayout.fitting(width: width) == expected)
    }

    @Test("список рядом с картой не уже 360")
    func listKeepsItsWidth() {
        for width in stride(from: CGFloat(780), through: 1600, by: 10) {
            guard case .duo(let map) = WavePicksLayout.fitting(width: width) else {
                Issue.record("на \(width) карта пропала")
                continue
            }
            #expect(width - 2 * WavePicksLayout.margin - WavePicksLayout.columnGap - map >= WavePicksLayout.listMin)
        }
    }

    @Test("курс без сети не задать и при подборке с сервера; причина подборки из телефона важнее", arguments: [
        (nil, true, nil),
        (nil, false, .unreachable),
        (.authFailed, false, .authFailed),
        (.unreachable, true, .unreachable),
    ] as [(WavePicksFallback?, Bool, WavePicksFallback?)])
    func steeringNeedsTheServer(picks: WavePicksFallback?, isOnline: Bool, expected: WavePicksFallback?) {
        #expect(WavePicksFallback.steering(picks: picks, isOnline: isOnline) == expected)
    }

    @Test("в низком окне и на крупном шрифте полка вайбов листается со списком")
    func shelfPinning() {
        #expect(WavePicksLayout.pinsShelf(height: 640, isLargeType: false))
        #expect(!WavePicksLayout.pinsShelf(height: 639, isLargeType: false))
        #expect(!WavePicksLayout.pinsShelf(height: 1300, isLargeType: true))
    }

    @Test("капсула открывает волну, только когда играет она")
    func capsuleTarget() {
        #expect(WaveCapsuleTarget.opening(isPlayingWave: true, isLiveStream: false, isAbsent: false) == .wave)
        #expect(WaveCapsuleTarget.opening(isPlayingWave: false, isLiveStream: false, isAbsent: false) == .player)
        #expect(WaveCapsuleTarget.opening(isPlayingWave: true, isLiveStream: true, isAbsent: false) == .player)
        #expect(WaveCapsuleTarget.opening(isPlayingWave: true, isLiveStream: false, isAbsent: true) == .player)
    }
}

/// Строка под полем на широком экране.
@Suite("Широкая подборка: ответ волны")
@MainActor
struct WavePicksSayTests {

    @Test("курс не трогали: строка пустая, «почему» и «начну с …» остаются экрану волны")
    func quietByDefault() {
        #expect(WavePicksSay.make(WaveFixtures.start, isDragging: false) == nil)
        #expect(WavePicksSay.make(WaveFixtures.playing, isDragging: false) == nil)
    }

    @Test("ошибка целиком по нажатию, рядом «Повторить» и «Перемешать», если сервер музыки жив")
    func failure() throws {
        var data = WaveFixtures.failed
        data.canShuffleLibrary = true
        let say = try #require(WavePicksSay.make(data, isDragging: false))
        #expect(say.text == data.failure)
        #expect(say.mark == .failure && say.opensWhole && say.showsRetry && say.showsShuffle)

        data.canShuffleLibrary = false
        #expect(WavePicksSay.make(data, isDragging: false)?.showsShuffle == false)
    }

    @Test("ответ на фразу виден и важнее подписи курса")
    func answer() throws {
        let data = WaveFixtures.answered
        let say = try #require(WavePicksSay.make(data, isDragging: false))
        #expect(say.text == data.state?.answer)
        #expect(say.opensWhole)
        #expect(say.showsReset == (data.state?.isDefault == false))
    }

    @Test("ждём ответ или включение: спиннер с текстом")
    func waiting() {
        #expect(WavePicksSay.make(WaveFixtures.asking, isDragging: false) == WavePicksSay(text: "Думаю…", mark: .spinner))
        #expect(WavePicksSay.make(WaveFixtures.loading, isDragging: false) == WavePicksSay(text: "Включаю волну", mark: .spinner))
    }

    @Test("тянут точку: что рядом; отпустили — снова пусто")
    func dragging() throws {
        let say = try #require(WavePicksSay.make(WaveFixtures.dragging, isDragging: true))
        #expect(say.text.hasPrefix("Рядом: "))
        #expect(WavePicksSay.make(WaveFixtures.dragging, isDragging: false) == nil)
    }

    @Test("нажатая стрелка пишется сразу, вернуть «как обычно» можно после ответа")
    func course() throws {
        var data = WaveFixtures.start
        data.pendingCourse = "энергичнее"
        #expect(WavePicksSay.make(data, isDragging: false) == WavePicksSay(text: "Курс · Энергичнее"))

        data.pendingCourse = nil
        data.state = WaveFixtures.state(course: WaveCourse(x: 0.7, y: 0.8, label: "энергичнее"), isDefault: false)
        #expect(WavePicksSay.make(data, isDragging: false) == WavePicksSay(text: "Курс · Энергичнее", showsReset: true))
    }
}
