// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import ImageIO
import SwiftUI
import Testing
@testable import Cassette

@MainActor
@Suite("WrappedShareCard")
struct WrappedShareCardTests {

    // MARK: Картинка

    /// Четыре случая из макета; PNG остаются во временной папке, чтобы сверить с макетом глазами.
    @Test(arguments: ["usual", "long", "one-hour", "no-cover"])
    func imageIsFullSizeAndShowsTheCover(name: String) async throws {
        let long = "The World Is a Beautiful Place & I Am No Longer Afraid to Die"
        let card = switch name {
        case "usual": card(hours: 486.2, artist: "Red Hot Chili Peppers", cover: .orange)
        case "long": card(hours: 1284, artist: long, cover: .teal)
        case "one-hour": card(hours: 1.5, artist: "Кино", cover: .blue)
        default: card(hours: 322, artist: "Massive Attack", cover: nil)
        }
        let png = try #require(await WrappedShareCardRenderer.png(card))
        let url = FileManager.default.temporaryDirectory.appending(path: "wrapped-card-\(name).png")
        try png.write(to: url)
        print("wrapped card: \(url.path)")

        let image = try Pixels(png: png)
        try #require(image.width == 1080)
        try #require(image.height == 1920)
        // Угол обложки: у карточки без неё там заглушка в тоне фона. Фон всегда киноварь.
        let corner = image[1060, 1400], background = image[20, 1400]
        #expect(background.distance(to: .init(r: 0xD6, g: 0x3A, b: 0x0C)) < 12)
        #expect(corner != background)
        #expect((corner.distance(to: background) > 80) == (card.cover != nil))
        // Число лежит поверх обложки: белое ниже её верхнего края.
        #expect((60..<1060).contains { image[$0, 505].isWhite })
        // И не доходит до правого края ближе 10 pt.
        #expect(!(100..<490).contains { y in (1050..<1080).contains { image[$0, y].isWhite } })
    }

    @Test func sharedFileIsNamedAfterTheYear() {
        #expect(WrappedShareImage(year: 2026, png: Data()).fileName == "Мой 2026 в Moozig.png")
    }

    // MARK: Текст

    @Test(arguments: [
        (0.0, 0, "часов"), (0.71, 42, "минуты"), (1.99, 1, "час"), (322, 322, "часа"), (486.9, 486, "часов"), (1211, 1211, "часов"),
    ])
    func captionFollowsTheNumber(hours: Double, value: Int, unit: String) {
        let card = card(hours: hours, artist: nil, cover: nil)
        #expect(card.total.value == value)
        #expect(card.caption == "\(unit) музыки в 2026")
    }

    @Test func blankArtistLeavesNoLine() {
        #expect(card(hours: 10, artist: nil, cover: nil).artistName == nil)
        #expect(card(hours: 10, artist: "  ", cover: nil).artistName == nil)
    }

    @Test func numberShrinksOnlyWhenItDoesNotFit() {
        #expect(WrappedCardFit.numberSize("1", maxWidth: WrappedShareCardView.numberWidth) == 178)
        #expect(WrappedCardFit.numberSize("486", maxWidth: WrappedShareCardView.numberWidth) == 178)
        let four = WrappedCardFit.numberSize("8088", maxWidth: WrappedShareCardView.numberWidth)
        #expect(four < 178 && four > 100)
    }

    @Test func artistTakesAtMostTwoLines() {
        let short = WrappedCardFit.artist("Кино", maxWidth: 312)
        #expect(short.lines == ["Кино"] && short.size == 38)
        let two = WrappedCardFit.artist("Red Hot Chili Peppers", maxWidth: 312)
        #expect(two.lines == ["Red Hot", "Chili Peppers"] && two.size == 38)
        let name = "The World Is a Beautiful Place & I Am No Longer Afraid to Die"
        let long = WrappedCardFit.artist(name, maxWidth: 312)
        #expect(long.lines.count == 2 && long.lines.joined(separator: " ") == name)
        #expect(long.size < 38 && long.size > 17)
    }

    // MARK: Раскладка экрана

    @Test func cardFitsAboveTheButtons() {
        for size in [CGSize(width: 375, height: 647), CGSize(width: 402, height: 778), CGSize(width: 1180, height: 776)] {
            let scale = WrappedClosingSlide.cardScale(in: size, below: 82)
            #expect(360 * scale <= size.width - 32 + 0.01)
            #expect(640 * scale + 8 + 82 <= size.height + 0.01)
        }
        #expect(WrappedClosingSlide.cardScale(in: CGSize(width: 1024, height: 1300), below: 82) == 1.25)
    }

    // MARK: Сборка

    @Test func secondPrepareDoesNotStartWhileTheFirstRuns() async {
        let (entered, enter) = AsyncStream.makeStream(of: Void.self)
        let (released, release) = AsyncStream.makeStream(of: Void.self)
        var renders = 0
        let model = WrappedShareCardModel(year: 2026, data: data(hours: 1, artist: nil), loadCover: { nil }, render: { _ in
            renders += 1
            guard renders == 1 else { return Data([2]) }
            enter.finish()
            for await _ in released {}
            return Data([1])
        })
        let first = Task { await model.prepare() }
        for await _ in entered {}
        await model.prepare()
        release.finish()
        await first.value
        #expect(renders == 1)
        guard case .ready = model.phase else { Issue.record("картинка не готова"); return }
    }

    @Test func coverBelongsToTheArtistOnTheCard() {
        #expect(WrappedShareCardView.coverArtId(data(hours: 1, artist: "Кино", albums: ["Yes", "Кино"])) == "al-Кино")
        #expect(WrappedShareCardView.coverArtId(data(hours: 1, artist: "Кино", albums: ["Yes"])) != "al-Yes")
        #expect(WrappedShareCardView.coverArtId(data(hours: 1, artist: nil, albums: ["Yes"])) == "al-Yes")
    }

    /// The closure is the player's own: a stub that ignores the card does not see a broken one.
    @Test func realRendererGetsTheCard() async throws {
        let model = WrappedShareCardModel(year: 2026, data: data(hours: 1.5, artist: "Кино"), loadCover: { nil },
                                          render: { await WrappedShareCardRenderer.png($0) })
        await model.prepare()
        guard case .ready(let image) = model.phase else { Issue.record("картинка не готова"); return }
        #expect(try Pixels(png: image.png).width == 1080)
    }

    @Test func failureIsShownAndRetryRecovers() async throws {
        var result: Data?
        var coverLoads = 0
        let cover = try solidCover(.orange)
        let model = WrappedShareCardModel(year: 2026, data: data(hours: 1, artist: nil), loadCover: {
            coverLoads += 1
            return cover
        }, render: { _ in result })
        await model.prepare()
        guard case .failed = model.phase else { Issue.record("ошибка не показана"); return }

        result = Data([1])
        await model.prepare()
        guard case .ready(let image) = model.phase else { Issue.record("повтор не сработал"); return }
        #expect(image.png == result)
        #expect(coverLoads == 1)
    }

    // MARK: Фикстуры

    private func card(hours: Double, artist: String?, cover: Color?) -> WrappedShareCardView {
        WrappedShareCardView(year: 2026, data: data(hours: hours, artist: artist),
                             cover: cover.flatMap { try? solidCover($0) })
    }

    private func solidCover(_ color: Color) throws -> PlatformImage {
        let renderer = ImageRenderer(content: color.frame(width: 600, height: 600))
        let image = try #require(renderer.cgImage)
        #if canImport(UIKit)
        return UIImage(cgImage: image)
        #else
        return NSImage(cgImage: image, size: CGSize(width: 600, height: 600))
        #endif
    }

    private func data(hours: Double, artist: String?, albums: [String] = []) -> WrappedData {
        let artists = artist.map {
            [TopArtistEntry(rank: 1, artistId: "a", name: $0, totalSecondsListened: 1, playCount: 1, uniqueTracks: 1)]
        } ?? []
        return WrappedData(
            period: .year(2026), serverId: "srv", generatedAt: Date(timeIntervalSince1970: 0),
            totalSecondsListened: hours * 3600, totalTracksPlayed: 1, totalUniqueTracks: 1, totalUniqueArtists: 1,
            totalUniqueAlbums: 1, topTracks: [],
            topAlbums: albums.enumerated().map {
                TopAlbumEntry(rank: $0 + 1, albumId: "al-\($1)", title: "", artistName: $1, totalSecondsListened: 1,
                              playCount: 1, uniqueTracks: 1)
            },
            topArtists: artists, dominantGenre: nil, streakDays: 0,
            firstTrackOfPeriod: nil, lastTrackOfPeriod: nil
        )
    }
}

/// Пиксели PNG в RGBA, начало сверху слева.
private struct Pixels {
    struct Pixel: Equatable {
        let r, g, b: UInt8
        var isWhite: Bool { min(r, g, b) > 245 }
        func distance(to other: Pixel) -> Int {
            abs(Int(r) - Int(other.r)) + abs(Int(g) - Int(other.g)) + abs(Int(b) - Int(other.b))
        }
    }

    let width: Int
    let height: Int
    private let bytes: [UInt8]

    init(png: Data) throws {
        let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
        #expect(CGImageSourceGetType(source) as String? == "public.png")
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        width = image.width
        height = image.height
        var buffer = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = CGContext(data: &buffer, width: image.width, height: image.height, bitsPerComponent: 8,
                                bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        try #require(context).draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        bytes = buffer
    }

    subscript(x: Int, y: Int) -> Pixel {
        let i = (y * width + x) * 4
        return Pixel(r: bytes[i], g: bytes[i + 1], b: bytes[i + 2])
    }
}
