#if os(macOS)
import Testing
import SwiftUI
import AppKit
@testable import Cassette

/// Снимки экрана «Волна» на фикстурах для сверки с прототипом глазами: PNG в /tmp/cassette-wave-screen/.
/// Не проверка пикселей: тест падает, только если снимок не получился. Обложки берутся из пакета
/// прототипа; включается переменной WAVE_SNAPSHOTS (TEST_RUNNER_WAVE_SNAPSHOTS=1) и без пакета выключен.
nonisolated private let waveCoversDir = "/tmp/music-wave-design/wave-pack/covers"

@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["WAVE_SNAPSHOTS"] != nil
    && FileManager.default.fileExists(atPath: waveCoversDir)))
struct WaveMapSnapshotTests {
    static let coversDir = waveCoversDir
    /// Песочница тест-хоста может не пускать в /tmp: тогда WAVE_SNAPSHOTS_OUT внутри контейнера.
    static let outDir = ProcessInfo.processInfo.environment["WAVE_SNAPSHOTS_OUT"] ?? "/tmp/cassette-wave-screen"

    /// Обложки фикстур по albumId (альбом назван id своего первого трека).
    private func hints() -> WaveRenderHints {
        var covers: [String: PlatformImage] = [:]
        for album in WaveFixtures.map.albums {
            let file = "\(Self.coversDir)/\(album.albumId.dropFirst(3)).jpg"
            if let image = NSImage(contentsOfFile: file) { covers[album.albumId] = image }
        }
        return WaveRenderHints(covers: covers, isStatic: true)
    }

    private func palette(_ data: WaveScreenData) -> WaveRoomPalette {
        // Цвет комнаты как дал бы DominantColorExtractor: средний цвет обложки текущего трека.
        guard let id = data.current?.coverId,
              let image = NSImage(contentsOfFile: "\(Self.coversDir)/\(id.dropFirst(3)).jpg"),
              let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let small = rep.cgImage.flatMap(averageColor) else { return .neutral }
        return WaveRoomPalette(red: small.r, green: small.g, blue: small.b)
    }

    private func averageColor(_ image: CGImage) -> (r: Double, g: Double, b: Double)? {
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return (Double(pixel[0]) / 255, Double(pixel[1]) / 255, Double(pixel[2]) / 255)
    }

    @discardableResult
    private func render<V: View>(_ view: V, size: CGSize, name: String) throws -> URL {
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        renderer.scale = 2
        let image = try #require(renderer.cgImage, "снимок \(name) не отрисовался")
        let rep = NSBitmapImageRep(cgImage: image)
        let data = try #require(rep.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(atPath: Self.outDir, withIntermediateDirectories: true)
        let url = URL(fileURLWithPath: "\(Self.outDir)/\(name).png")
        try data.write(to: url)
        return url
    }

    @Test func macStates() throws {
        let hints = hints()
        for (name, data) in WaveFixtures.all {
            let player = data.isPlayingWave ? WaveFixtures.player(playing: data.failure == nil) : nil
            let view = WaveScreenContent(data: data, actions: WaveActions(), player: player,
                                         palette: palette(data), style: .wide)
                .environment(\.waveRenderHints, hints)
            try render(view, size: CGSize(width: 1440, height: 900), name: "mac-\(name)")
        }
    }

    @Test func phoneStates() throws {
        let hints = hints()
        let states: [(String, WaveScreenData)] = [
            ("start", WaveFixtures.start), ("loading", WaveFixtures.loading),
            ("playing", WaveFixtures.playing), ("error", WaveFixtures.failed),
        ]
        // Экран, статус-бар сверху и низ под плашкой «Курс» (52 pt) с таббаром: SE без полосы «домой».
        let phones: [(String, CGSize, CGFloat, CGFloat)] = [
            ("", CGSize(width: 402, height: 874), 54, 172),
            ("se-", CGSize(width: 375, height: 667), 20, 138),
            ("promax-", CGSize(width: 440, height: 956), 62, 172),
        ]
        for (phone, size, top, bottom) in phones {
            for (name, data) in states {
                let player = data.isPlayingWave ? WaveFixtures.player(playing: data.failure == nil) : nil
                let room = palette(data)
                let view = ZStack(alignment: .bottom) {
                    WaveScreenContent(data: data, actions: WaveActions(), player: player, palette: room, style: .compact)
                        .safeAreaPadding(EdgeInsets(top: top, leading: 0, bottom: bottom, trailing: 0))
                    WaveCourseMiniPlayer(data: data, actions: WaveActions(), onOpen: {})
                        .frame(height: 52)
                        .background(Color.white.opacity(0.1), in: Capsule())
                        .padding(.horizontal, 16)
                        .padding(.bottom, bottom - 64)
                }
                .environment(\.waveRenderHints, hints)
                try render(view, size: size, name: "phone-\(phone)\(name)")
            }
        }
    }

    @Test func phoneCourseSheet() throws {
        let hints = hints()
        for (name, data) in [("sheet", WaveFixtures.playing), ("sheet-answer", WaveFixtures.answered)] {
            let view = WaveCourseSheet(data: data, actions: WaveActions(), palette: palette(data))
                .environment(\.waveRenderHints, hints)
            try render(view, size: CGSize(width: 402, height: 818), name: "phone-\(name)")
        }
    }
}
#endif
