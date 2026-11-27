import CoreGraphics
import Foundation

// Чистая логика экрана «Волна»: геометрия карты, выбор видимых обложек, тексты.
// Без SwiftUI, чтобы покрывалось тестами (CassetteTests/WaveMapLayoutTests).

/// Точка в плоскости курса: x 0 «Только моё» … 1 «Незнакомое», y 0 «Спокойнее» … 1 «Энергичнее».
nonisolated struct WavePoint: Hashable, Sendable {
    var x: Double
    var y: Double
}

/// Отступы поля карты, внутри которых лежит облако обложек (под кнопками по краям).
nonisolated struct WaveMapInsets: Hashable, Sendable {
    var top: CGFloat
    var leading: CGFloat
    var bottom: CGFloat
    var trailing: CGFloat
}

/// Перевод курса ↔ точки карты. Облако `bounds` растянуто на поле внутри отступов, y вверх.
nonisolated struct WaveMapGeometry: Hashable, Sendable {
    let size: CGSize
    let insets: WaveMapInsets
    let minX: Double, maxX: Double, minY: Double, maxY: Double

    init(size: CGSize, insets: WaveMapInsets, bounds: WaveBounds?) {
        self.size = size
        self.insets = insets
        // Вырожденная ось (одна точка) растягивается на весь диапазон 0…1.
        let b = bounds ?? WaveBounds(minX: 0, maxX: 1, minY: 0, maxY: 1)
        if b.maxX - b.minX > 1e-6 { minX = b.minX; maxX = b.maxX } else { minX = 0; maxX = 1 }
        if b.maxY - b.minY > 1e-6 { minY = b.minY; maxY = b.maxY } else { minY = 0; maxY = 1 }
    }

    var field: CGRect {
        CGRect(x: insets.leading, y: insets.top,
               width: max(1, size.width - insets.leading - insets.trailing),
               height: max(1, size.height - insets.top - insets.bottom))
    }

    func point(_ p: WavePoint) -> CGPoint { point(x: p.x, y: p.y) }

    func point(x: Double, y: Double) -> CGPoint {
        let f = field
        let nx = (x - minX) / (maxX - minX)
        let ny = (y - minY) / (maxY - minY)
        return CGPoint(x: f.minX + CGFloat(nx) * f.width, y: f.minY + CGFloat(1 - ny) * f.height)
    }

    /// Точка карты → курс, зажатый в облако `bounds`.
    func course(at p: CGPoint) -> WavePoint {
        let f = field
        let nx = Double((p.x - f.minX) / f.width)
        let ny = 1 - Double((p.y - f.minY) / f.height)
        return clamp(WavePoint(x: minX + nx * (maxX - minX), y: minY + ny * (maxY - minY)))
    }

    func clamp(_ p: WavePoint) -> WavePoint {
        WavePoint(x: min(maxX, max(minX, p.x)), y: min(maxY, max(minY, p.y)))
    }
}

/// Обложка альбома, выбранная на карту, с местом в точках карты.
nonisolated struct WaveTile: Hashable, Sendable, Identifiable {
    var id: String { albumId }
    let albumId: String
    let coverArt: String
    let album: String
    let artist: String
    let center: CGPoint

    func moved(to point: CGPoint) -> WaveTile {
        WaveTile(albumId: albumId, coverArt: coverArt, album: album, artist: artist, center: point)
    }
}

nonisolated enum WaveMapLayout {
    /// Шаг кнопок курса, как на сервере (`POST /nudge`).
    static let nudgeStep = 0.15
    /// Меньше этого сдвиг не виден: кнопка такого сдвига гаснет.
    static let minVisibleMove = 0.02
    /// Точка курса не уходит дальше этого от ближайшей обложки.
    static let cloudReach = 0.09

    // MARK: Видимые обложки

    /// Одна обложка на ячейку сетки. В ячейке побеждает альбом из `priority` (раньше в списке выше),
    /// затем ближний к `focus`. Если ячеек с обложками больше `maxCount`, сетка укрупняется, пока
    /// не влезет: карта остаётся покрытой по всей площади, но не каша из 2000 обложек.
    /// Центр обложки остаётся у её настоящей точки, но не выходит из своей ячейки, поэтому
    /// соседние обложки не налезают друг на друга. Ячейки под `avoid` (кнопки) пропускаются,
    /// кроме приоритетных.
    static func visibleTiles(
        albums: [WaveMapAlbum],
        geometry: WaveMapGeometry,
        tileSize: CGFloat,
        spacing: CGFloat,
        maxCount: Int,
        priority: [String] = [],
        focus: WavePoint? = nil,
        avoid: [CGRect] = []
    ) -> [WaveTile] {
        guard !albums.isEmpty, geometry.size.width > 0, geometry.size.height > 0, maxCount > 0 else { return [] }
        let rank = Dictionary(priority.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let focusPoint = focus.map { geometry.point($0) }
        let points = albums.map { geometry.point(x: $0.x, y: $0.y) }

        var cell = tileSize + spacing
        var winners: [Int: Int] = [:]   // ключ ячейки → индекс альбома
        for _ in 0..<12 {
            winners = pickWinners(points: points, albums: albums, cell: cell, size: geometry.size,
                                  rank: rank, focus: focusPoint, avoid: avoid)
            if winners.count <= maxCount { break }
            cell *= 1.12
        }

        let columns = max(1, Int(geometry.size.width / cell))
        let originX = (geometry.size.width - CGFloat(columns) * cell) / 2
        let rows = max(1, Int(geometry.size.height / cell))
        let originY = (geometry.size.height - CGFloat(rows) * cell) / 2
        let slack = max(0, (cell - tileSize - spacing / 2) / 2)
        let half = tileSize / 2

        return winners.sorted { $0.key < $1.key }.map { key, index in
            let col = key % columns, row = key / columns
            let cx = originX + (CGFloat(col) + 0.5) * cell
            let cy = originY + (CGFloat(row) + 0.5) * cell
            let p = points[index]
            var x = min(cx + slack, max(cx - slack, p.x))
            var y = min(cy + slack, max(cy - slack, p.y))
            x = min(geometry.size.width - half, max(half, x))
            y = min(geometry.size.height - half, max(half, y))
            let a = albums[index]
            return WaveTile(albumId: a.albumId, coverArt: a.coverArt ?? a.albumId,
                            album: a.album, artist: a.artist, center: CGPoint(x: x, y: y))
        }
    }

    private static func pickWinners(
        points: [CGPoint], albums: [WaveMapAlbum], cell: CGFloat, size: CGSize,
        rank: [String: Int], focus: CGPoint?, avoid: [CGRect]
    ) -> [Int: Int] {
        let columns = max(1, Int(size.width / cell))
        let rows = max(1, Int(size.height / cell))
        let originX = (size.width - CGFloat(columns) * cell) / 2
        let originY = (size.height - CGFloat(rows) * cell) / 2
        var winners: [Int: Int] = [:]
        var scores: [Int: (Int, CGFloat)] = [:]
        for (i, p) in points.enumerated() {
            let col = min(columns - 1, max(0, Int((p.x - originX) / cell)))
            let row = min(rows - 1, max(0, Int((p.y - originY) / cell)))
            let r = rank[albums[i].albumId] ?? Int.max
            if r == Int.max, !avoid.isEmpty {
                let rect = CGRect(x: originX + CGFloat(col) * cell, y: originY + CGFloat(row) * cell, width: cell, height: cell)
                if avoid.contains(where: { $0.intersects(rect) }) { continue }
            }
            let d = focus.map { hypot(p.x - $0.x, p.y - $0.y) } ?? 0
            let key = row * columns + col
            if let s = scores[key], (s.0, s.1) <= (r, d) { continue }
            scores[key] = (r, d)
            winners[key] = i
        }
        return winners
    }

    /// Обложка под курсором (для подсказки «Альбом — Исполнитель»).
    static func tile(at p: CGPoint, in tiles: [WaveTile], tileSize: CGFloat) -> WaveTile? {
        let half = tileSize / 2
        return tiles.last { abs($0.center.x - p.x) <= half && abs($0.center.y - p.y) <= half }
    }

    // MARK: Курс

    /// Расстояние в плоскости курса; энергия чуть весомее, как на сервере.
    static func distance(_ a: WavePoint, _ b: WavePoint) -> Double {
        hypot(a.x - b.x, (a.y - b.y) * 1.1)
    }

    /// Ближайшие к точке альбомы, ближний первым.
    static func nearestAlbums(to p: WavePoint, in albums: [WaveMapAlbum], count: Int = 1) -> [WaveMapAlbum] {
        guard count > 0 else { return [] }
        if count == 1 {
            return albums.min { distance(p, WavePoint(x: $0.x, y: $0.y)) < distance(p, WavePoint(x: $1.x, y: $1.y)) }.map { [$0] } ?? []
        }
        return Array(albums.sorted { distance(p, WavePoint(x: $0.x, y: $0.y)) < distance(p, WavePoint(x: $1.x, y: $1.y)) }.prefix(count))
    }

    /// Точка во время тяги прижимается к облаку: дальше `cloudReach` от ближайшего альбома не уходит.
    static func pullToCloud(_ p: WavePoint, albums: [WaveMapAlbum]) -> WavePoint {
        guard let nearest = nearestAlbums(to: p, in: albums).first else { return p }
        let n = WavePoint(x: nearest.x, y: nearest.y)
        let d = distance(p, n)
        guard d > cloudReach else { return p }
        let k = cloudReach / d
        return WavePoint(x: n.x + (p.x - n.x) * k, y: n.y + (p.y - n.y) * k)
    }

    /// Кнопка направления жива, только если сдвиг на шаг (с зажатием в облако) заметен.
    static func canNudge(_ dir: WaveNudge, from course: WavePoint, bounds: WaveBounds) -> Bool {
        switch dir {
        case .up:    return min(bounds.maxY, course.y + nudgeStep) - course.y > minVisibleMove
        case .down:  return course.y - max(bounds.minY, course.y - nudgeStep) > minVisibleMove
        case .left:  return course.x - max(bounds.minX, course.x - nudgeStep) > minVisibleMove
        case .right: return min(bounds.maxX, course.x + nudgeStep) - course.x > minVisibleMove
        }
    }

    // MARK: След сессии

    /// Сколько переходов следа рисовать: старше этого не видно вовсе.
    static let trailLength = 5

    /// Прозрачность перехода по возрасту (0 = последний): два последних заметны, старые почти гаснут.
    static func trailOpacity(age: Int) -> Double {
        switch age {
        case 0: return 0.55
        case 1: return 0.3
        default: return 0.06
        }
    }

    /// Отрезки следа: последние шаги истории и текущий трек, старые первыми.
    static func trailSegments(_ points: [CGPoint]) -> [(from: CGPoint, to: CGPoint, opacity: Double)] {
        let tail = Array(points.suffix(trailLength + 1))
        guard tail.count > 1 else { return [] }
        return (1..<tail.count).map { i in
            (tail[i - 1], tail[i], trailOpacity(age: tail.count - 1 - i))
        }
    }

    /// Зажигание обложки при повороте идёт волной от точки: задержка по расстоянию, до 0.28 с.
    static func litDelay(distance: CGFloat, radius: CGFloat) -> Double {
        guard radius > 0 else { return 0 }
        return min(0.28, Double(distance / radius) * 0.07)
    }

    // MARK: Помехи

    /// Центр квадрата со стороной `2 * half`, сдвинутый так, чтобы квадрат не заходил под кнопки
    /// `avoid` (с зазором `gap`) и не вылезал за поле `size`. Сдвиг наименьший: по одной оси, к ближнему краю.
    static func clear(_ center: CGPoint, half: CGFloat, of avoid: [CGRect], gap: CGFloat = 4, in size: CGSize) -> CGPoint {
        func inside(_ p: CGPoint) -> CGPoint {
            CGPoint(x: min(max(p.x, half), max(half, size.width - half)),
                    y: min(max(p.y, half), max(half, size.height - half)))
        }
        func covers(_ r: CGRect, _ p: CGPoint) -> Bool {
            p.x > r.minX + 0.01 && p.x < r.maxX - 0.01 && p.y > r.minY + 0.01 && p.y < r.maxY - 0.01
        }
        let zones = avoid.map { $0.insetBy(dx: -(half + gap), dy: -(half + gap)) }
        var p = inside(center)
        // Уход из-под одной кнопки может завести под другую: несколько попыток, не больше числа кнопок.
        for _ in 0...zones.count {
            guard let zone = zones.first(where: { covers($0, p) }) else { return p }
            let options = [
                CGPoint(x: zone.minX, y: p.y), CGPoint(x: zone.maxX, y: p.y),
                CGPoint(x: p.x, y: zone.minY), CGPoint(x: p.x, y: zone.maxY),
            ].map(inside).filter { !covers(zone, $0) }
            guard let best = options.min(by: { hypot($0.x - p.x, $0.y - p.y) < hypot($1.x - p.x, $1.y - p.y) }) else { return p }
            p = best
        }
        return p
    }

    /// iPhone: насколько поднять низ экрана Волны над плашкой «Курс», с зазором `gap`. Плашки нет
    /// или она ниже — 0; больше `limit` не бывает, чтобы неверный замер не съел экран.
    static func accessoryReserve(contentBottom: CGFloat, accessoryTop: CGFloat?, gap: CGFloat = 8, limit: CGFloat = 120) -> CGFloat {
        guard let accessoryTop else { return 0 }
        return min(limit, max(0, contentBottom - accessoryTop + gap))
    }
}

// MARK: - Тексты

nonisolated enum WaveText {
    /// «Who Got Da Props (2021 Remaster)» → основное и хвост издания, который идёт второй строкой тише.
    static func splitTitle(_ title: String) -> (main: String, tail: String?) {
        let markers = [" (", " [", " - ", " – ", " feat.", " ft.", " Feat."]
        var cut: String.Index?
        for m in markers {
            if let r = title.range(of: m), r.lowerBound > title.startIndex {
                if cut == nil || r.lowerBound < cut! { cut = r.lowerBound }
            }
        }
        guard let cut else { return (title, nil) }
        let main = title[..<cut].trimmingCharacters(in: .whitespaces)
        var tail = title[cut...].trimmingCharacters(in: .whitespaces)
        for dash in ["- ", "– "] where tail.hasPrefix(dash) { tail = String(tail.dropFirst(dash.count)) }
        guard !main.isEmpty, !tail.isEmpty else { return (title, nil) }
        return (main, tail)
    }

    /// Текст, укороченный по концу фразы: сколько целых предложений влезает в `maxLength`.
    /// Если не влезает и первое, отдаётся первое целиком (дальше его режет lineLimit).
    static func trimToSentence(_ text: String, maxLength: Int) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maxLength else { return trimmed }
        // Конец предложения: знак, за которым пробел или конец, и не внутри «…» («N.Y. State of Mind»).
        var sentences: [String] = []
        var current = ""
        var quotes = 0
        let chars = Array(trimmed)
        for (i, ch) in chars.enumerated() {
            current.append(ch)
            if ch == "«" { quotes += 1 }
            if ch == "»" { quotes = max(0, quotes - 1) }
            let atBreak = i + 1 == chars.count || chars[i + 1].isWhitespace
            if quotes == 0, atBreak, ".!?…".contains(ch) {
                sentences.append(current)
                current = ""
            }
        }
        if !current.trimmingCharacters(in: .whitespaces).isEmpty { sentences.append(current) }
        var out = ""
        for s in sentences {
            let next = out + s
            if next.trimmingCharacters(in: .whitespaces).count > maxLength { break }
            out = next
        }
        let result = out.trimmingCharacters(in: .whitespaces)
        return result.isEmpty ? (sentences.first ?? trimmed).trimmingCharacters(in: .whitespaces) : result
    }

    /// Кусок текста; `ref` = id трека, если кусок его называет (жирный, подсветка на карте).
    struct Piece: Hashable, Sendable {
        let text: String
        let ref: String?
    }

    /// Находит в ответе названия треков: «Исполнитель «Трек»», «Трек» в ёлочках или просто название.
    static func refs(in text: String, tracks: [WaveTrack]) -> [(range: Range<String.Index>, id: String)] {
        var found: [(range: Range<String.Index>, id: String)] = []
        for t in tracks {
            let main = splitTitle(t.title).main
            let firstArtist = t.artist.components(separatedBy: ", ").first ?? t.artist
            var candidates = [
                "\(t.artist) «\(t.title)»", "\(firstArtist) «\(t.title)»",
                "\(t.artist) «\(main)»", "\(firstArtist) «\(main)»",
                "«\(t.title)»", "«\(main)»",
            ]
            if main.count >= 4 { candidates.append(main) }
            for c in candidates {
                var searchStart = text.startIndex
                var hit: Range<String.Index>?
                while let r = text.range(of: c, range: searchStart..<text.endIndex) {
                    if !found.contains(where: { $0.range.overlaps(r) }) { hit = r; break }
                    searchStart = r.upperBound
                }
                if let hit { found.append((hit, t.id)); break }
            }
        }
        return found.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    /// Текст словами для раскладки потоком: слово = куски (жирная ссылка может кончаться
    /// внутри слова, «Horsemen»,» — запятая остаётся обычной и не отрывается).
    static func words(_ text: String, refs: [(range: Range<String.Index>, id: String)] = []) -> [[Piece]] {
        var words: [[Piece]] = []
        var word: [Piece] = []
        var chunk = ""
        var chunkRef: String?
        func flushChunk() {
            if !chunk.isEmpty { word.append(Piece(text: chunk, ref: chunkRef)) }
            chunk = ""
        }
        func flushWord() {
            flushChunk()
            if !word.isEmpty { words.append(word) }
            word = []
        }
        var i = text.startIndex
        while i < text.endIndex {
            let ch = text[i]
            if ch == " " || ch == "\n" {
                flushWord()
            } else {
                let ref = refs.first { $0.range.contains(i) }?.id
                if ref != chunkRef { flushChunk(); chunkRef = ref }
                chunk.append(ch)
            }
            i = text.index(after: i)
        }
        flushWord()
        return words
    }

    /// Разбивка слов на строки. `balanced` выравнивает длины строк (как text-wrap: balance),
    /// не увеличивая их числа. `overflow` = какое-то слово шире строки.
    static func lineBreaks(widths: [CGFloat], space: CGFloat, maxWidth: CGFloat, balanced: Bool)
        -> (lines: [Range<Int>], overflow: Bool) {
        guard !widths.isEmpty else { return ([], false) }
        let overflow = widths.contains { $0 > maxWidth + 0.5 }
        let greedy = greedyLines(widths: widths, space: space, maxWidth: maxWidth)
        guard balanced, greedy.count > 1, !overflow else { return (greedy, overflow) }
        var lo = widths.max() ?? 0
        var hi = maxWidth
        var best = greedy
        for _ in 0..<18 {
            let mid = (lo + hi) / 2
            let attempt = greedyLines(widths: widths, space: space, maxWidth: mid)
            if attempt.count <= greedy.count { best = attempt; hi = mid } else { lo = mid }
        }
        return (best, overflow)
    }

    private static func greedyLines(widths: [CGFloat], space: CGFloat, maxWidth: CGFloat) -> [Range<Int>] {
        var lines: [Range<Int>] = []
        var start = 0
        var lineWidth: CGFloat = 0
        for (i, w) in widths.enumerated() {
            if i > start, lineWidth + space + w > maxWidth + 0.5 {
                lines.append(start..<i)
                start = i
                lineWidth = w
            } else {
                lineWidth += (i > start ? space : 0) + w
            }
        }
        lines.append(start..<widths.count)
        return lines
    }

    /// «Дальше: Jacal «resonance»» — исполнитель первым именем.
    static func nextLine(_ track: WaveTrack) -> String {
        let artist = track.artist.components(separatedBy: ", ").first ?? track.artist
        return "\(artist) «\(splitTitle(track.title).main)»"
    }
}
