import SwiftUI

/// Свет «комнаты» волны из цвета обложки: тёмный тон сверху вниз и акцент (прогресс, лайк,
/// кольцо текущего трека на карте). Комната всегда тёмная, чтобы белый текст читался на любой обложке.
nonisolated struct WaveRoomPalette: Hashable, Sendable {
    /// HSB тона обложки; nil = обложки ещё нет, нейтральная комната.
    let hue: Double
    let saturation: Double
    let brightness: Double
    let isNeutral: Bool

    static let neutral = WaveRoomPalette(hue: 0, saturation: 0, brightness: 0.5, isNeutral: true)

    init(hue: Double, saturation: Double, brightness: Double, isNeutral: Bool = false) {
        self.hue = hue
        self.saturation = saturation
        self.brightness = brightness
        self.isNeutral = isNeutral
    }

    /// Из sRGB-компонент 0…1.
    init(red: Double, green: Double, blue: Double) {
        let maxC = max(red, green, blue), minC = min(red, green, blue)
        let delta = maxC - minC
        var h = 0.0
        if delta > 1e-6 {
            if maxC == red { h = ((green - blue) / delta).truncatingRemainder(dividingBy: 6) }
            else if maxC == green { h = (blue - red) / delta + 2 }
            else { h = (red - green) / delta + 4 }
            h /= 6
            if h < 0 { h += 1 }
        }
        self.init(hue: h, saturation: maxC > 0 ? delta / maxC : 0, brightness: maxC)
    }

    /// Насыщенность комнаты: серые обложки дают почти серую комнату, яркие — густую.
    private var roomSaturation: Double { isNeutral ? 0 : min(0.85, saturation * 1.05) }

    /// Верх комнаты (#260906 у Black Moon).
    var top: Color { Color(hue: hue, saturation: roomSaturation, brightness: isNeutral ? 0.11 : 0.15) }
    /// Низ комнаты (#140201).
    var bottom: Color { Color(hue: hue, saturation: roomSaturation, brightness: isNeutral ? 0.05 : 0.075) }
    /// Акцент один на всё приложение (CassetteAccent тёмной темы, комната всегда тёмная): обложка красит
    /// только комнату, действия одного цвета.
    var accent: Color { Color(red: 1, green: 107 / 255, blue: 87 / 255) }
    /// Поверхность листа и плашек поверх комнаты.
    var surface: Color { Color(hue: hue, saturation: roomSaturation * 0.6, brightness: isNeutral ? 0.17 : 0.2) }
}

extension WaveRoomPalette {
    /// Из цвета, который отдал DominantColorExtractor; `.clear` (не извлечён) = нейтральная.
    init(color: Color) {
        let r = color.resolve(in: EnvironmentValues())
        if r.opacity < 0.01 {
            self = .neutral
        } else {
            self.init(red: Double(r.red), green: Double(r.green), blue: Double(r.blue))
        }
    }

    /// Комната первого кадра: цвет обложки из кэша, синхронно; нет цвета — нейтральная, перекрасит `follow`.
    @MainActor
    static func initial(coverId: String?, cachedColor: (String) -> Color?) -> WaveRoomPalette {
        coverId.flatMap(cachedColor).map(WaveRoomPalette.init(color:)) ?? .neutral
    }
}

/// Фон «комнаты»: тон сверху вниз, без плывущих пятен.
struct WaveRoomBackground: View {
    let palette: WaveRoomPalette

    var body: some View {
        LinearGradient(colors: [palette.top, palette.bottom], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
    }
}
