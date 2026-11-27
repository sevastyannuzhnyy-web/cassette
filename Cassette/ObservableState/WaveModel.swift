import Foundation
import Observation

/// Состояние и действия экрана «Волна» (docs/wave-api.md). Единственный вход UI в волну:
/// экран, рейка, полоса плеера и iOS-плашка «Курс» зовут только эти методы.
/// Сидит в AppContainer (`waveModel`), читается через `appContainer?.waveModel`.
@Observable
@MainActor
final class WaveModel {
    enum Phase: Equatable {
        case idle           // волна ни разу не включалась в этой сессии: экран «Включить волну»
        case loading        // первый /map + /state или переподключение
        case ready          // есть state, очередь играет или на паузе
        case failed(String) // сервер недоступен: текст для человека, кнопка «Повторить» зовёт retry()
    }

    private(set) var phase: Phase = .idle
    /// Карта библиотеки по альбомам; кэшируется, обновляется по ETag.
    private(set) var map: WaveMap?
    /// Последний ответ сервера. queue[0] = играет сейчас.
    private(set) var state: WaveState?
    /// Идёт /ask: поле словами показывает ожидание, повторная отправка заблокирована.
    private(set) var isAsking = false
    /// Курс, пока человек тянет точку (до отпускания), чтобы карта двигалась без сети.
    var draftCourse: (x: Double, y: Double)?
    /// True, когда текущее воспроизведение запущено волной (а не альбомом/плейлистом).
    private(set) var isPlayingWave = false

    var current: WaveTrack? { state?.queue.first }
    var upNext: [WaveTrack] { Array((state?.queue ?? []).dropFirst()) }

    init() {}

    /// «Включить волну»: грузит карту и state, начинает играть queue[0] через PlayerService.
    func start() async {}
    /// «Повторить» после ошибки: продолжает с того же места.
    func retry() async {}
    /// Чипы «Энергичнее / Спокойнее / Только моё / Незнакомое» и стрелки ↑↓ на iOS.
    func nudge(_ dir: WaveNudge) async {}
    /// Отпускание точки на карте или клик по карте.
    func setCourse(x: Double, y: Double) async {}
    /// «Как обычно».
    func reset() async {}
    /// Поле «Скажи словами».
    func ask(_ text: String) async {}
    /// Лайк/снятие лайка текущего (звезда Navidrome + событие).
    func toggleLike() async {}
    /// «Не нравится»: трек уходит навсегда, играет следующий.
    func dislike() async {}
    /// «Дальше».
    func skip() async {}
}
