import Testing
import SwiftUI
import SwiftData
@testable import Cassette

/// Снимки экрана «Волна» на фикстурах для сверки с прототипом глазами: PNG в /tmp/cassette-wave-screen/.
/// Не проверка пикселей: тест падает, только если снимок не получился. Обложки берутся из пакета
/// прототипа, без него цветные заглушки; включается переменной WAVE_SNAPSHOTS (TEST_RUNNER_WAVE_SNAPSHOTS=1).
nonisolated private let waveCoversDir = "/tmp/music-wave-design/wave-pack/covers"

@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["WAVE_SNAPSHOTS"] != nil))
struct WaveMapSnapshotTests {
    static let coversDir = waveCoversDir
    /// Песочница тест-хоста может не пускать в /tmp: тогда WAVE_SNAPSHOTS_OUT внутри контейнера.
    static let outDir = ProcessInfo.processInfo.environment["WAVE_SNAPSHOTS_OUT"] ?? "/tmp/cassette-wave-screen"

    /// Обложки фикстур по albumId (альбом назван id своего первого трека).
    private func hints() -> WaveRenderHints {
        var covers: [String: PlatformImage] = [:]
        for album in WaveFixtures.map.albums {
            covers[album.albumId] = cover(album.albumId)
        }
        return WaveRenderHints(covers: covers, isStatic: true)
    }

    private func cover(_ albumId: String) -> PlatformImage? {
        if let image = PlatformImage(contentsOfFile: "\(Self.coversDir)/\(albumId.dropFirst(3)).jpg") { return image }
        let seed = albumId.unicodeScalars.reduce(0) { ($0 * 31 + Int($1.value)) % 997 }
        let color = Color(hue: Double(seed) / 997, saturation: 0.55, brightness: 0.8)
        let art = ZStack { color; Circle().fill(.white.opacity(0.5)).padding(CGFloat(16 + seed % 20)) }.frame(width: 80, height: 80)
        #if os(macOS)
        return ImageRenderer(content: art).nsImage
        #else
        return ImageRenderer(content: art).uiImage
        #endif
    }

    private func palette(_ data: WaveScreenData) -> WaveRoomPalette {
        // Цвет комнаты как дал бы DominantColorExtractor: средний цвет обложки текущего трека.
        guard let image = data.current.flatMap({ cover($0.albumId) }) else { return .neutral }
        #if os(macOS)
        let pixels = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        #else
        let pixels = image.cgImage
        #endif
        guard let small = pixels.flatMap(averageColor) else { return .neutral }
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
        let downloads = DownloadService(serverService: MockServerService(), modelContainer: try ModelContainer.cassette(inMemory: true),
                                        toastService: ToastService(), cacheSettings: CacheSettings())
        let view = view.environment(DominantColorExtractor())
            .environment(ArtworkImageCache(downloadService: downloads, libraryService: CoverTestLibraryService()))
        #if os(macOS)
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        renderer.scale = 2
        let image = try #require(renderer.cgImage, "снимок \(name) не отрисовался")
        let rep = NSBitmapImageRep(cgImage: image)
        let data = try #require(rep.representation(using: .png, properties: [:]))
        #else
        // Окном, а не ImageRenderer: ползунки и прокрутка на iOS из UIKit, рендерер их не рисует.
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = UIHostingController(rootView: view.ignoresSafeArea())
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let data = UIGraphicsImageRenderer(size: size, format: format).pngData { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        #endif
        try FileManager.default.createDirectory(atPath: Self.outDir, withIntermediateDirectories: true)
        let url = URL(fileURLWithPath: "\(Self.outDir)/\(name).png")
        try data.write(to: url)
        return url
    }

    @Test func macStates() throws {
        let hints = hints()
        for (name, data) in WaveFixtures.all + [("drag", WaveFixtures.dragging)] {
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
        for (name, data) in [("sheet", WaveFixtures.playing), ("sheet-answer", WaveFixtures.answered), ("sheet-drag", WaveFixtures.dragging)] {
            let view = WaveCourseSheet(data: data, actions: WaveActions(), palette: palette(data))
                .environment(\.waveRenderHints, hints)
            try render(view, size: CGSize(width: 402, height: 818), name: "phone-\(name)")
        }
    }
}
