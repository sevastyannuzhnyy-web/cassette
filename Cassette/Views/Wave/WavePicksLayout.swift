import CoreGraphics

/// Раскладка «Что включить?» по измеренной ширине экрана, а не по устройству.
nonisolated enum WavePicksLayout: Equatable {
    /// Колонка iPhone: курс в листе.
    case phone
    /// Подборка слева, карта волны справа.
    case duo(map: CGFloat)

    static let margin: CGFloat = 40
    static let columnGap: CGFloat = 40
    static let mapMax: CGFloat = 400
    static let mapMin: CGFloat = 300
    static let listMin: CGFloat = 360

    /// Первой сжимается карта, список не уже `listMin`; не помещаются обе — раскладка iPhone.
    static func fitting(width: CGFloat) -> WavePicksLayout {
        let map = min(mapMax, width - 2 * margin - columnGap - listMin)
        return map >= mapMin ? .duo(map: map) : .phone
    }

    /// Полка вайбов стоит над списком, пока списку под ней хватает высоты; иначе листается вместе с ним.
    static func pinsShelf(height: CGFloat, isLargeType: Bool) -> Bool {
        height >= 640 && !isLargeType
    }
}

/// Что открывает клик по капсуле плеера (мак и iPad).
nonisolated enum WaveCapsuleTarget: Equatable {
    /// Полный экран волны.
    case wave
    /// Полный плеер.
    case player

    static func opening(isPlayingWave: Bool, isLiveStream: Bool, isAbsent: Bool) -> WaveCapsuleTarget {
        isPlayingWave && !isLiveStream && !isAbsent ? .wave : .player
    }
}

extension WaveCapsuleTarget {
    @MainActor
    init(_ container: AppContainer?) {
        self = container.map {
            .opening(isPlayingWave: $0.waveModel.isPlayingWave, isLiveStream: $0.playerState.isLiveStream,
                     isAbsent: $0.waveModel.isAbsent)
        } ?? .player
    }
}
