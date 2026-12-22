import SwiftUI
import Testing
@testable import Cassette

/// Фон страницы альбома, плейлиста и исполнителя: тот же цвет обложки, но такой тёмный, что белый текст читается.
@MainActor
@Suite("Тема страницы из обложки")
struct PlaylistThemeTests {
    private static let covers = ["#FFFFFF", "#FFFF00", "#00FF00", "#FF0000", "#0000FF", "#A3C7B4", "#F4D9C6", "#808080", "#21181E", "#000000"]

    private func lab(_ color: Color) throws -> OKLab {
        let (r, g, b) = try #require(CassetteColors.sRGBComponents(of: color))
        return OKLab(red: r, green: g, blue: b)
    }

    /// Контраст белого текста с прозрачностью `alpha` поверх фона.
    private func contrast(white alpha: Double, on color: Color) throws -> Double {
        let (r, g, b) = try #require(CassetteColors.sRGBComponents(of: color))
        let mixed = Color(.sRGB, red: alpha + (1 - alpha) * r, green: alpha + (1 - alpha) * g, blue: alpha + (1 - alpha) * b)
        return CassetteColors.contrastRatio(try #require(CassetteColors.sRGBLuminance(of: mixed)),
                                            try #require(CassetteColors.sRGBLuminance(of: color)))
    }

    @Test("Светлота не выше 0.30, а вторичный и третичный текст не ниже 4.5:1", arguments: covers)
    func readableOnAnyCover(hex: String) throws {
        let theme = PlaylistTheme(dominantColor: Color(hex: hex))
        #expect(try lab(theme.dominantColor).lightness <= Color.deepLightness + 0.005)
        #expect(try contrast(white: 0.72, on: theme.dominantColor) >= 4.5)
        #expect(try contrast(white: 0.62, on: theme.dominantColor) >= 4.5)
        #expect(theme.colorScheme == .dark)
    }

    @Test("Тон обложки остаётся", arguments: ["#FFFF00", "#00FF00", "#FF0000", "#0000FF", "#A3C7B4", "#F4D9C6"])
    func keepsHue(hex: String) throws {
        let cover = try lab(Color(hex: hex)), page = try lab(PlaylistTheme(dominantColor: Color(hex: hex)).dominantColor)
        let turn = abs(atan2(cover.b, cover.a) - atan2(page.b, page.a))
        #expect(min(turn, 2 * .pi - turn) < 0.12)
        #expect(hypot(page.a, page.b) > 0.01)
    }

    @Test("Тёмная обложка не меняется, цвета ещё нет: страница по системе")
    func darkAndUnresolved() throws {
        let dark = Color(hex: "#21181E")
        #expect(PlaylistTheme(dominantColor: dark).dominantColor == dark)
        let none = PlaylistTheme(dominantColor: .clear)
        #expect(!none.isThemed)
        #expect(none.colorScheme == nil)
    }
}
