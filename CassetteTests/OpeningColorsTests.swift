import Testing
import SwiftUI
@testable import Cassette

/// Цвет, с которым экран встаёт в первом кадре: комната полного плеера и «Слушать» на странице альбома.
@MainActor
@Suite struct OpeningColorsTests {
    private func rgb(_ color: Color) -> [Float] {
        let r = color.resolve(in: EnvironmentValues())
        return [r.red, r.green, r.blue, r.opacity].map { ($0 * 100).rounded() / 100 }
    }

    private func luminance(_ color: Color) -> Double {
        let r = color.resolve(in: EnvironmentValues())
        func lin(_ c: Float) -> Double { let c = Double(c); return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r.red) + 0.7152 * lin(r.green) + 0.0722 * lin(r.blue)
    }

    private func contrast(_ a: Color, _ b: Color) -> Double {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    // MARK: Комната полного плеера

    @Test("Цвет обложки в кэше: плеер открывается в нём, а не в нейтральной")
    func initialPaletteFromCache() {
        let red = Color(red: 0.85, green: 0.2, blue: 0.15)
        let palette = WaveRoomPalette.initial(coverId: "al-1") { $0 == "al-1" ? red : nil }
        #expect(!palette.isNeutral)
        #expect(palette == WaveRoomPalette(color: red))
    }

    @Test("Цвета в кэше нет или нет трека: нейтральная комната")
    func initialPaletteNeutralWithoutCache() {
        #expect(WaveRoomPalette.initial(coverId: "al-1") { _ in nil } == .neutral)
        #expect(WaveRoomPalette.initial(coverId: nil) { _ in .red } == .neutral)
        #expect(WaveRoomPalette.initial(coverId: "al-1") { _ in .clear } == .neutral)
    }

    // MARK: «Слушать» над обложкой

    @Test("Цвета обложки нет: нейтральная кнопка по теме, подпись видна")
    func neutralButtonWithoutColor() {
        let dark = CassetteColors.heroButtonVariant(on: .clear, colorScheme: .dark)
        #expect(rgb(dark.background) == rgb(.white))
        #expect(rgb(dark.foreground) == rgb(.black))
        let light = CassetteColors.heroButtonVariant(on: .clear, colorScheme: .light)
        #expect(rgb(light.background) == rgb(.black))
        #expect(rgb(light.foreground) == rgb(.white))
    }

    @Test("Обложка с цветом: подпись читается на кнопке при любой теме",
          arguments: [
            Color(red: 0.08, green: 0.03, blue: 0.02),   // тёмная
            Color(red: 0.95, green: 0.92, blue: 0.82),   // светлая
            Color(red: 0.55, green: 0.45, blue: 0.40),   // середина
            Color(red: 0.85, green: 0.20, blue: 0.15),   // насыщенная
          ])
    func labelReadableOnCover(_ cover: Color) {
        for scheme in [ColorScheme.dark, .light] {
            let variant = CassetteColors.heroButtonVariant(on: cover, colorScheme: scheme)
            #expect(variant.foreground.resolve(in: EnvironmentValues()).opacity > 0.99)
            #expect(contrast(variant.background, variant.foreground) >= 3)
        }
    }

    @Test("Тёмная обложка: белая кнопка с подписью цвета обложки; светлая: тёмная кнопка с белой подписью")
    func coverDecidesVariant() {
        let darkCover = Color(red: 0.08, green: 0.03, blue: 0.02)
        let onDark = CassetteColors.heroButtonVariant(on: darkCover, colorScheme: .light)
        #expect(rgb(onDark.background) == rgb(.white))
        #expect(rgb(onDark.foreground) == rgb(darkCover))
        let lightCover = Color(red: 0.95, green: 0.92, blue: 0.82)
        let onLight = CassetteColors.heroButtonVariant(on: lightCover, colorScheme: .dark)
        #expect(luminance(onLight.background) < 0.2)
        #expect(rgb(onLight.foreground) == rgb(.white))
    }
}
