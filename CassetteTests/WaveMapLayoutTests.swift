import Testing
import CoreGraphics
import Foundation
import SwiftUI
@testable import Cassette

/// Логика карты и текстов экрана «Волна»: геометрия, отбор обложек, курс, след, тексты.
@Suite struct WaveMapLayoutTests {
    private let insets = WaveMapInsets(top: 70, leading: 40, bottom: 70, trailing: 40)
    private let bounds = WaveBounds(minX: 0.05, maxX: 0.95, minY: 0.1, maxY: 0.9)

    private func album(_ id: String, _ x: Double, _ y: Double) -> WaveMapAlbum {
        WaveMapAlbum(albumId: id, coverArt: nil, artist: "A\(id)", album: "Album \(id)", x: x, y: y, trackCount: 1)
    }

    private func track(_ id: String, _ title: String, _ artist: String) -> WaveTrack {
        WaveTrack(id: id, title: title, artist: artist, album: "", albumId: "al-\(id)", coverArt: nil,
                  duration: 200, x: 0.5, y: 0.5, energySource: .audiomuse, isNew: false, why: "")
    }

    /// 2000 альбомов по всей плоскости, детерминированно.
    private func library(_ n: Int = 2000) -> [WaveMapAlbum] {
        var seed: UInt64 = 42
        func next() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) / Double(1 << 53)
        }
        return (0..<n).map { album("a\($0)", 0.05 + next() * 0.9, 0.1 + next() * 0.8) }
    }

    // MARK: Геометрия

    @Test func geometryMapsBoundsCornersToFieldCorners() {
        let g = WaveMapGeometry(size: CGSize(width: 780, height: 590), insets: insets, bounds: bounds)
        let topLeft = g.point(x: 0.05, y: 0.9)
        let bottomRight = g.point(x: 0.95, y: 0.1)
        #expect(abs(topLeft.x - 40) < 0.001 && abs(topLeft.y - 70) < 0.001)
        #expect(abs(bottomRight.x - 740) < 0.001 && abs(bottomRight.y - 520) < 0.001)
    }

    @Test func geometryRoundTripsAndClampsToBounds() {
        let g = WaveMapGeometry(size: CGSize(width: 780, height: 590), insets: insets, bounds: bounds)
        let p = WavePoint(x: 0.42, y: 0.63)
        let back = g.course(at: g.point(p))
        #expect(abs(back.x - p.x) < 1e-9 && abs(back.y - p.y) < 1e-9)
        let outside = g.course(at: CGPoint(x: -100, y: 900))
        #expect(outside == WavePoint(x: 0.05, y: 0.1))
    }

    @Test func degenerateBoundsStretchToUnitRange() {
        let g = WaveMapGeometry(size: CGSize(width: 200, height: 200), insets: WaveMapInsets(top: 0, leading: 0, bottom: 0, trailing: 0),
                                bounds: WaveBounds(minX: 0.5, maxX: 0.5, minY: 0.3, maxY: 0.3))
        let p = g.point(x: 0.5, y: 0.5)
        #expect(p.x.isFinite && p.y.isFinite)
        #expect(abs(p.x - 100) < 0.001 && abs(p.y - 100) < 0.001)
    }

    // MARK: Видимые обложки

    @Test func visibleTilesStayUnderBudgetForBigLibrary() {
        let g = WaveMapGeometry(size: CGSize(width: 780, height: 590), insets: insets, bounds: bounds)
        let tiles = WaveMapLayout.visibleTiles(albums: library(), geometry: g, tileSize: 40, spacing: 6, maxCount: 110)
        #expect(tiles.count <= 110)
        #expect(tiles.count >= 60)
        #expect(Set(tiles.map(\.albumId)).count == tiles.count)
    }

    @Test func visibleTilesDoNotOverlap() {
        let g = WaveMapGeometry(size: CGSize(width: 780, height: 590), insets: insets, bounds: bounds)
        let size: CGFloat = 40
        let tiles = WaveMapLayout.visibleTiles(albums: library(), geometry: g, tileSize: size, spacing: 6, maxCount: 110)
        for (i, a) in tiles.enumerated() {
            for b in tiles[(i + 1)...] {
                let apart = abs(a.center.x - b.center.x) >= size - 0.5 || abs(a.center.y - b.center.y) >= size - 0.5
                #expect(apart, "\(a.albumId) и \(b.albumId) налезают")
            }
        }
    }

    @Test func visibleTilesStayInsideMap() {
        let size = CGSize(width: 362, height: 362)
        let g = WaveMapGeometry(size: size, insets: WaveMapInsets(top: 46, leading: 18, bottom: 46, trailing: 18), bounds: bounds)
        let tiles = WaveMapLayout.visibleTiles(albums: library(), geometry: g, tileSize: 24, spacing: 3, maxCount: 90)
        #expect(!tiles.isEmpty && tiles.count <= 90)
        for t in tiles {
            #expect(t.center.x >= 12 && t.center.x <= size.width - 12)
            #expect(t.center.y >= 12 && t.center.y <= size.height - 12)
        }
    }

    @Test func priorityAlbumWinsItsCell() {
        let g = WaveMapGeometry(size: CGSize(width: 780, height: 590), insets: insets, bounds: bounds)
        var albums = library()
        // Текущий альбом в гуще облака: его ячейку оспаривают десятки соседей.
        albums.append(album("now", 0.5, 0.5))
        let tiles = WaveMapLayout.visibleTiles(albums: albums, geometry: g, tileSize: 40, spacing: 6, maxCount: 110,
                                               priority: ["now"], focus: WavePoint(x: 0.2, y: 0.2))
        #expect(tiles.contains { $0.albumId == "now" })
    }

    @Test func focusPicksNearestAlbumInCell() {
        let g = WaveMapGeometry(size: CGSize(width: 400, height: 400), insets: WaveMapInsets(top: 0, leading: 0, bottom: 0, trailing: 0),
                                bounds: WaveBounds(minX: 0, maxX: 1, minY: 0, maxY: 1))
        let albums = [album("far", 0.51, 0.51), album("near", 0.505, 0.505)]
        let tiles = WaveMapLayout.visibleTiles(albums: albums, geometry: g, tileSize: 40, spacing: 6, maxCount: 10,
                                               focus: WavePoint(x: 0.5, y: 0.5))
        #expect(tiles.map(\.albumId) == ["near"])
    }

    @Test func avoidRectsSkipOrdinaryAlbumsButKeepPriority() {
        let g = WaveMapGeometry(size: CGSize(width: 400, height: 400), insets: WaveMapInsets(top: 0, leading: 0, bottom: 0, trailing: 0),
                                bounds: WaveBounds(minX: 0, maxX: 1, minY: 0, maxY: 1))
        let albums = [album("under", 0.5, 0.98), album("hot", 0.1, 0.98), album("free", 0.5, 0.5)]
        let chip = CGRect(x: 0, y: 0, width: 400, height: 30)
        let tiles = WaveMapLayout.visibleTiles(albums: albums, geometry: g, tileSize: 40, spacing: 6, maxCount: 10,
                                               priority: ["hot"], avoid: [chip])
        let ids = Set(tiles.map(\.albumId))
        #expect(ids == ["hot", "free"])
    }

    @Test func emptyInputsGiveNoTiles() {
        let g = WaveMapGeometry(size: .zero, insets: insets, bounds: bounds)
        #expect(WaveMapLayout.visibleTiles(albums: library(10), geometry: g, tileSize: 40, spacing: 6, maxCount: 10).isEmpty)
        let g2 = WaveMapGeometry(size: CGSize(width: 400, height: 400), insets: insets, bounds: bounds)
        #expect(WaveMapLayout.visibleTiles(albums: [], geometry: g2, tileSize: 40, spacing: 6, maxCount: 10).isEmpty)
    }

    @Test func tileHitTest() {
        let tiles = [
            WaveTile(albumId: "a", coverArt: "a", album: "", artist: "", center: CGPoint(x: 100, y: 100)),
            WaveTile(albumId: "b", coverArt: "b", album: "", artist: "", center: CGPoint(x: 200, y: 100)),
        ]
        #expect(WaveMapLayout.tile(at: CGPoint(x: 115, y: 90), in: tiles, tileSize: 40)?.albumId == "a")
        #expect(WaveMapLayout.tile(at: CGPoint(x: 150, y: 100), in: tiles, tileSize: 40) == nil)
    }

    // MARK: Место под точку курса

    private let phone = WaveMapMetrics.phone
    private let phoneField = CGSize(width: 350, height: 350)
    /// Середина поля, край и угол: у края обложке некуда отойти по прямой.
    private let courses = [CGPoint(x: 175, y: 175), CGPoint(x: 18, y: 160), CGPoint(x: 332, y: 332), CGPoint(x: 18, y: 18)]

    private func tile(_ x: CGFloat, _ y: CGFloat) -> WaveTile {
        WaveTile(albumId: "t", coverArt: "t", album: "", artist: "", center: CGPoint(x: x, y: y))
    }

    private func part(_ tile: WaveTile, from course: CGPoint, avoid: [CGRect] = []) -> WaveTile {
        WaveMapLayout.part(tile, from: course, dot: phone.dot, half: phone.tile / 2, reach: phone.partReach,
                           avoid: avoid, in: phoneField)
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    @Test("Размеры из макета: точка 28 на iPhone и iPad, 36 на Mac, обложки отходят в радиусе 78 везде")
    func metricsFollowTheMockup() {
        #expect(WaveMapMetrics.phone.dot == 28)
        #expect(WaveMapMetrics.mac.dot == 36)
        #if os(macOS)
        #expect(WaveMapMetrics.side.dot == 36)
        #else
        #expect(WaveMapMetrics.side.dot == 28)
        #endif
        for metrics in [WaveMapMetrics.phone, .side, .mac] { #expect(metrics.partReach == 78) }
    }

    @Test("Обложка ровно под точкой курса отходит, точку видно целиком")
    func tileUnderTheDotMovesAway() {
        let clear = WaveMapLayout.partRadius(dot: 28, half: 12)
        #expect(clear == 31)
        for course in courses {
            let parted = part(tile(course.x, course.y), from: course)
            #expect(parted.center.x.isFinite && parted.center.y.isFinite)
            #expect(distance(parted.center, course) >= clear - 0.001)
            #expect(parted.scale == 0.74)
            #expect(part(tile(course.x, course.y), from: course) == parted)
        }
    }

    @Test("За радиусом расступания обложка стоит на месте")
    func farTileStays() {
        let course = CGPoint(x: 175, y: 175)
        let far = tile(175 + 100, 175)
        #expect(part(far, from: course) == far)
        #expect(part(far, from: course).home == far.center)
    }

    @Test("Обложки расступаются по порядку: ближняя остаётся ближней, все в поле и не на точке")
    func partingKeepsOrderAndField() {
        for course in courses {
            var last: (before: CGFloat, after: CGFloat) = (-1, 0)
            var tiles: [WaveTile] = []
            for x in stride(from: CGFloat(12), through: 338, by: 6.5) {
                for y in stride(from: CGFloat(12), through: 338, by: 6.5) { tiles.append(tile(x, y)) }
            }
            for t in tiles.sorted(by: { distance($0.center, course) < distance($1.center, course) }) {
                let parted = part(t, from: course)
                let before = distance(t.center, course), after = distance(parted.center, course)
                #expect(after >= 31 - 0.001 && after >= before - 0.001)
                #expect(after >= last.after - 0.001, "порядок сбился на \(before) от \(course)")
                #expect(parted.center.x >= 12 - 0.001 && parted.center.x <= 338.001)
                #expect(parted.center.y >= 12 - 0.001 && parted.center.y <= 338.001)
                #expect(distance(parted.home, t.center) < 0.001)
                last = (before, after)
            }
        }
    }

    @Test("Кнопка направления рядом с точкой не загоняет обложку обратно на точку")
    func partingNearChipKeepsTheDotClear() {
        let chip = CGRect(x: 104, y: 16, width: 142, height: 36)
        let course = CGPoint(x: 175, y: 70)
        for x in stride(from: CGFloat(110), through: 240, by: 5) {
            let parted = part(tile(x, 68), from: course, avoid: [chip])
            #expect(distance(parted.center, course) >= 31 - 0.001)
        }
    }

    @Test("Тап по отодвинутой обложке ведёт к её настоящему месту, мимо обложек в саму точку")
    func tapOnPartedTileLeadsHome() {
        let course = CGPoint(x: 175, y: 175)
        let parted = part(tile(185, 175), from: course)
        #expect(parted.center.x > 205)
        let target = WaveMapLayout.target(ofTap: parted.center, in: [parted], tileSize: 24)
        #expect(distance(target, CGPoint(x: 185, y: 175)) < 0.001)
        // На прежнем месте обложки её уже не видно.
        #expect(WaveMapLayout.tile(at: CGPoint(x: 185, y: 175), in: [parted], tileSize: 24) == nil)
        #expect(WaveMapLayout.target(ofTap: CGPoint(x: 185, y: 175), in: [parted], tileSize: 24) == CGPoint(x: 185, y: 175))
        // Обложка ужата: за её видимым краем тап уже мимо.
        let edge = CGPoint(x: parted.center.x + 11, y: parted.center.y)
        #expect(WaveMapLayout.tile(at: edge, in: [parted], tileSize: 24) == nil)
    }

    @Test("Линия другой длины встаёт сразу, той же едет за обложками")
    func pathPointsInterpolateOnlyEqualLengths() {
        let a = WavePathPoints(points: [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0)])
        let b = WavePathPoints(points: [CGPoint(x: 10, y: 0), CGPoint(x: 20, y: 0)])
        var half = b - a
        half.scale(by: 0.5)
        #expect((a + half).points == [CGPoint(x: 5, y: 0), CGPoint(x: 15, y: 0)])
        let short = WavePathPoints(points: [CGPoint(x: 3, y: 3)])
        #expect(a + (short - a) == a)
        #expect(short + (a - short) == short)
    }

    // MARK: Ползунок «Только моё · Незнакомое»

    @Test("Ход ползунка курса: облако карты; без карты и с одной точкой хода нет")
    func courseRangeFollowsBounds() {
        #expect(WaveMapLayout.courseRange(WaveBounds(minX: 0.44, maxX: 0.9, minY: 0, maxY: 1)) == 0.44...0.9)
        #expect(WaveMapLayout.courseRange(nil) == nil)
        #expect(WaveMapLayout.courseRange(WaveBounds(minX: 0.5, maxX: 0.5, minY: 0, maxY: 1)) == nil)
        #expect(WaveMapLayout.courseRange(WaveBounds(minX: 0.6, maxX: 0.5, minY: 0, maxY: 1)) == nil)
    }

    @Test("VoiceOver читает курс словами, без процентов")
    func courseValueInWords() {
        let full = 0.0...1.0
        #expect(WaveTuneControls.courseValue(0, in: full) == "только моё")
        #expect(WaveTuneControls.courseValue(0.3, in: full) == "больше моего")
        #expect(WaveTuneControls.courseValue(0.55, in: full) == "как обычно")
        #expect(WaveTuneControls.courseValue(0.75, in: full) == "больше незнакомого")
        #expect(WaveTuneControls.courseValue(1, in: full) == "только незнакомое")
        #expect(WaveTuneControls.courseValue(0.44, in: 0.44...0.9) == "только моё")
    }

    // MARK: Курс

    @Test func nearestAlbumsAreSortedByDistance() {
        let albums = [album("x", 0.9, 0.9), album("y", 0.2, 0.2), album("z", 0.25, 0.3)]
        let near = WaveMapLayout.nearestAlbums(to: WavePoint(x: 0.21, y: 0.22), in: albums, count: 2)
        #expect(near.map(\.albumId) == ["y", "z"])
        #expect(WaveMapLayout.nearestAlbums(to: WavePoint(x: 0.9, y: 0.88), in: albums).map(\.albumId) == ["x"])
        #expect(WaveMapLayout.nearestAlbums(to: WavePoint(x: 0, y: 0), in: [], count: 3).isEmpty)
    }

    @Test func dragPointIsPulledBackToTheCloud() {
        let albums = [album("only", 0.5, 0.5)]
        let inside = WavePoint(x: 0.52, y: 0.51)
        #expect(WaveMapLayout.pullToCloud(inside, albums: albums) == inside)
        let pulled = WaveMapLayout.pullToCloud(WavePoint(x: 0.9, y: 0.5), albums: albums)
        let d = WaveMapLayout.distance(pulled, WavePoint(x: 0.5, y: 0.5))
        #expect(abs(d - WaveMapLayout.cloudReach) < 1e-9)
        #expect(pulled.x > 0.5 && abs(pulled.y - 0.5) < 1e-9)
    }

    @Test func nudgeButtonsGoOutAtTheEdges() {
        let b = WaveBounds(minX: 0.05, maxX: 0.95, minY: 0.1, maxY: 0.9)
        let middle = WavePoint(x: 0.5, y: 0.5)
        for dir in [WaveNudge.up, .down, .left, .right] {
            #expect(WaveMapLayout.canNudge(dir, from: middle, bounds: b))
        }
        let top = WavePoint(x: 0.5, y: 0.89)
        #expect(!WaveMapLayout.canNudge(.up, from: top, bounds: b))
        #expect(WaveMapLayout.canNudge(.down, from: top, bounds: b))
        let leftEdge = WavePoint(x: 0.05, y: 0.5)
        #expect(!WaveMapLayout.canNudge(.left, from: leftEdge, bounds: b))
        // Шаг упирается в край, но сдвиг ещё заметен: кнопка жива.
        #expect(WaveMapLayout.canNudge(.right, from: WavePoint(x: 0.9, y: 0.5), bounds: b))
    }

    // MARK: След

    @Test func trailFadesWithAgeAndKeepsOnlyRecentSteps() {
        let points = (0..<9).map { CGPoint(x: CGFloat($0) * 10, y: 0) }
        let segments = WaveMapLayout.trailSegments(points)
        #expect(segments.count == WaveMapLayout.trailLength)
        #expect(segments.last?.to == points.last)
        #expect(segments.last?.opacity == WaveMapLayout.trailOpacity(age: 0))
        #expect(segments[segments.count - 2].opacity == WaveMapLayout.trailOpacity(age: 1))
        #expect(WaveMapLayout.trailOpacity(age: 0) > WaveMapLayout.trailOpacity(age: 1))
        #expect(WaveMapLayout.trailOpacity(age: 1) > WaveMapLayout.trailOpacity(age: 2))
        #expect(WaveMapLayout.trailSegments([CGPoint(x: 1, y: 1)]).isEmpty)
    }

    @Test func litDelayGrowsWithDistanceAndIsCapped() {
        #expect(WaveMapLayout.litDelay(distance: 0, radius: 100) == 0)
        #expect(WaveMapLayout.litDelay(distance: 50, radius: 100) < WaveMapLayout.litDelay(distance: 100, radius: 100))
        #expect(WaveMapLayout.litDelay(distance: 10_000, radius: 100) == 0.28)
        #expect(WaveMapLayout.litDelay(distance: 10, radius: 0) == 0)
    }

    // MARK: Тексты

    @Test func titleSplitsEditionTail() {
        let plain = WaveText.splitTitle("Who Got Da Props")
        #expect(plain.main == "Who Got Da Props" && plain.tail == nil)
        let remaster = WaveText.splitTitle("Rape Me (2023 Remaster)")
        #expect(remaster.main == "Rape Me" && remaster.tail == "(2023 Remaster)")
        let dash = WaveText.splitTitle("resonance - midwest emo version")
        #expect(dash.main == "resonance" && dash.tail == "midwest emo version")
        #expect(WaveText.splitTitle("(Intro)").tail == nil)
    }

    @Test func whyIsTrimmedAtSentenceEnd() {
        let text = "Бруклин, 1993: дебют Black Moon. По звуку рядом с Nas из твоей библиотеки."
        #expect(WaveText.trimToSentence(text, maxLength: 200) == text)
        #expect(WaveText.trimToSentence(text, maxLength: 40) == "Бруклин, 1993: дебют Black Moon.")
        let long = "Очень длинная первая фраза без точки до самого конца строки"
        #expect(WaveText.trimToSentence(long, maxLength: 10) == long)
        // Точки внутри «…» и сокращений не режут фразу.
        let quoted = "Бруклин, 1993: дебют Black Moon, бит Da Beatminerz. По звуку рядом с «N.Y. State of Mind» Nas из твоей библиотеки."
        #expect(WaveText.trimToSentence(quoted, maxLength: 90) == "Бруклин, 1993: дебют Black Moon, бит Da Beatminerz.")
    }

    @Test func answerRefsFindNamedTracks() {
        let horsemen = track("t1", "The Four Horsemen (из фильма «Люди Икс: Апокалипсис»)", "Metallica")
        let duality = track("t2", "Duality", "Slipknot, Corey Taylor")
        let missing = track("t3", "Angry Again", "Megadeth")
        let text = "Начну с Metallica «The Four Horsemen», потом «Duality»."
        let refs = WaveText.refs(in: text, tracks: [horsemen, duality, missing])
        #expect(refs.map(\.id) == ["t1", "t2"])
        #expect(String(text[refs[0].range]) == "Metallica «The Four Horsemen»")
        #expect(String(text[refs[1].range]) == "«Duality»")
    }

    @Test func wordsKeepPunctuationOutsideBoldRef() {
        let text = "с Metallica «Horsemen», потом"
        let refs = WaveText.refs(in: text, tracks: [track("t1", "Horsemen", "Metallica")])
        let words = WaveText.words(text, refs: refs)
        #expect(words.count == 4)
        #expect(words[1] == [WaveText.Piece(text: "Metallica", ref: "t1")])
        #expect(words[2] == [WaveText.Piece(text: "«Horsemen»", ref: "t1"), WaveText.Piece(text: ",", ref: nil)])
        #expect(words[3] == [WaveText.Piece(text: "потом", ref: nil)])
    }

    @Test func lineBreaksBalanceWithoutAddingLines() {
        // «Who Got Da Props»: жадно 3 слова + 1, сбалансированно 2 + 2.
        let widths: [CGFloat] = [110, 100, 70, 150]
        let greedy = WaveText.lineBreaks(widths: widths, space: 15, maxWidth: 330, balanced: false)
        #expect(greedy.lines == [0..<3, 3..<4])
        let balanced = WaveText.lineBreaks(widths: widths, space: 15, maxWidth: 330, balanced: true)
        #expect(balanced.lines.count == 2)
        #expect(balanced.lines == [0..<2, 2..<4])
        #expect(!balanced.overflow)
    }

    @Test func lineBreaksReportOverflowingWord() {
        let result = WaveText.lineBreaks(widths: [50, 400], space: 10, maxWidth: 300, balanced: true)
        #expect(result.overflow)
        #expect(WaveText.lineBreaks(widths: [], space: 10, maxWidth: 300, balanced: true).lines.isEmpty)
    }

    @Test func nextLineUsesFirstArtistAndMainTitle() {
        let t = track("t", "resonance - midwest emo version", "Jacal, Someone")
        #expect(WaveText.nextLine(t) == "Jacal «resonance»")
    }

    // MARK: Комната

    @Test func roomPaletteFollowsCoverHue() {
        let red = WaveRoomPalette(red: 0.85, green: 0.2, blue: 0.15)
        #expect(red.hue < 0.05)
        #expect(red.saturation > 0.7)
        #expect(!red.isNeutral)
        let grey = WaveRoomPalette(red: 0.5, green: 0.5, blue: 0.5)
        #expect(grey.saturation == 0)
        let blue = WaveRoomPalette(red: 0.1, green: 0.2, blue: 0.9)
        #expect(blue.hue > 0.6 && blue.hue < 0.7)
    }

    // MARK: Помехи

    @Test("Плитка текущего трека уходит из-под кнопки направления и остаётся в поле")
    func clearMovesTileOffChip() {
        let size = CGSize(width: 600, height: 400)
        let top = CGRect(x: 229, y: 16, width: 142, height: 36)
        let left = CGRect(x: 16, y: 182, width: 146, height: 36)
        let half: CGFloat = 32.5

        func overlaps(_ p: CGPoint) -> Bool {
            let tile = CGRect(x: p.x - half, y: p.y - half, width: half * 2, height: half * 2)
            return [top, left].contains { $0.intersects(tile) }
        }
        func inField(_ p: CGPoint) -> Bool {
            p.x >= half && p.y >= half && p.x <= size.width - half && p.y <= size.height - half
        }

        // Под верхней кнопкой: уходит вниз, ближе всего.
        let underTop = WaveMapLayout.clear(CGPoint(x: 300, y: 30), half: half, of: [top, left], in: size)
        #expect(!overlaps(underTop) && inField(underTop))
        #expect(underTop.x == 300 && underTop.y > 52)
        // У самого края под левой кнопкой: выход за поле не годится, уходит по вертикали.
        let underLeft = WaveMapLayout.clear(CGPoint(x: 10, y: 200), half: half, of: [top, left], in: size)
        #expect(!overlaps(underLeft) && inField(underLeft))
        // Свободная точка не двигается.
        #expect(WaveMapLayout.clear(CGPoint(x: 300, y: 200), half: half, of: [top, left], in: size)
                == CGPoint(x: 300, y: 200))
    }

    @MainActor
    @Test("Пустая очередь до старта: одна короткая строка, без инструкций")
    func idleEmptyHint() {
        let data = WaveScreenData(phase: .idle, map: WaveFixtures.map, state: nil)
        let say = WaveSay.make(data, isDragging: false, suggesting: false)
        #expect(say.words.map { $0.map(\.text).joined() }.joined(separator: " ") == "Подберу под курс")
        #expect(say.quiet && say.label.isEmpty)
    }
}
