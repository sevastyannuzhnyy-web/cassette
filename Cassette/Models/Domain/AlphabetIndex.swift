// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation
import SwiftSonic

/// Одно правило букв для полосы справа и разделов списков: латиница A–Z, кириллица А–Я, «#» для
/// цифр, знаков и прочих алфавитов. Латинская A и кириллическая А разные буквы и не сливаются.
nonisolated enum AlphabetIndex {
    static let other = "#"

    /// Буква, под которой лежит имя: латиница без диакритики («Édith» → E), «Ё» вместе с «Е».
    static func letter(of name: String) -> String {
        guard let first = name.first else { return other }
        let upper = String(first).uppercased()
        guard let scalar = upper.unicodeScalars.first else { return other }
        // Кириллица до свёртки диакритики: иначе «Й» ушла бы в «И».
        if scalar.value == 0x0401 { return "Е" }
        if (0x0410...0x042F).contains(scalar.value) { return String(scalar) }
        let folded = upper.folding(options: .diacriticInsensitive, locale: nil)
        if let base = folded.unicodeScalars.first, (0x41...0x5A).contains(base.value) {
            return String(base)
        }
        return other
    }

    /// Порядок полосы: латиница, затем кириллица, затем «#».
    static func ordered(_ letters: Set<String>) -> [String] {
        letters.sorted { lhs, rhs in
            let l = rank(lhs), r = rank(rhs)
            return l != r ? l < r : lhs < rhs
        }
    }

    private static func rank(_ letter: String) -> Int {
        guard letter != other, let scalar = letter.unicodeScalars.first else { return 2 }
        return scalar.value < 0x0400 ? 0 : 1
    }
}

// MARK: - Разделы «Исполнителей»

nonisolated struct ArtistLetterSection: Identifiable, Sendable {
    let letter: String
    let artists: [ArtistID3]
    var id: String { letter }
}

nonisolated extension AlphabetIndex {
    /// Разделы по первой букве имени, собранные на телефоне: группы сервера кладут кириллицу в «#»,
    /// а X, Y, Z в один «XYZ». Внутри раздела порядок localizedStandardCompare.
    static func artistSections(from indexes: [ArtistIndex]) -> [ArtistLetterSection] {
        var byLetter: [String: [(key: String, artist: ArtistID3)]] = [:]
        for index in indexes {
            for artist in index.artist {
                let key = sortKey(of: artist.name, serverGroup: index.name)
                byLetter[letter(of: key), default: []].append((key, artist))
            }
        }
        return ordered(Set(byLetter.keys)).map { letter in
            let sorted = byLetter[letter, default: []].sorted { lhs, rhs in
                let order = lhs.key.localizedStandardCompare(rhs.key)
                if order != .orderedSame { return order == .orderedAscending }
                return lhs.artist.name.localizedStandardCompare(rhs.artist.name) == .orderedAscending
            }
            return ArtistLetterSection(letter: letter, artists: sorted.map(\.artist))
        }
    }

    /// Имя без артикля, если сервер (ignoredArticles) снял его: «The Beatles» лежит у сервера в «B».
    /// Список артиклей getArtists наружу не отдаёт, поэтому артикль виден по группе сервера.
    static func sortKey(of name: String, serverGroup: String) -> String {
        let groupLetters = Set(serverGroup.map { letter(of: String($0)) })
        guard !groupLetters.contains(letter(of: name)),
              let space = name.firstIndex(of: " ") else { return name }
        let article = name[..<space]
        let rest = name[space...].trimmingCharacters(in: .whitespaces)
        guard !rest.isEmpty,
              article.allSatisfy({ $0.isASCII && $0.isLetter }),
              groupLetters.contains(letter(of: rest)) else { return name }
        return rest
    }
}

// MARK: - Раскладка полосы

/// Буквы полосы под доступную высоту. Не влезают все — ряд сжимается, как системный указатель
/// iOS: буквы через одну позицию, между ними точка за пропущенные. Касание точки ведёт к
/// пропущенной букве пропорционально месту касания.
nonisolated struct AlphabetBarLayout: Equatable {
    enum Item: Hashable {
        case letter(String)
        /// Точка за пропущенные буквы; номер только для различия в ForEach.
        case dot(Int)
    }

    /// Высота строки с промежутком: 16 pt буква и 2 pt между строками.
    static let pitch: CGFloat = 18

    let letters: [String]
    let items: [Item]
    /// Номера букв из `letters`, за которые отвечает строка `items` с тем же номером.
    private let spans: [ClosedRange<Int>]

    init(letters: [String], height: CGFloat) {
        self.letters = letters
        let count = letters.count
        let capacity = max(1, Int((height + 2) / Self.pitch))
        guard count > capacity else {
            items = letters.map(Item.letter)
            spans = letters.indices.map { $0...$0 }
            return
        }
        let slots = capacity.isMultiple(of: 2) ? capacity - 1 : capacity
        let shown = max(2, (slots + 1) / 2)
        let picks = (0..<shown).map { Int((Double($0) * Double(count - 1) / Double(shown - 1)).rounded()) }
        var items: [Item] = []
        var spans: [ClosedRange<Int>] = []
        for (position, index) in picks.enumerated() {
            if position > 0, index - picks[position - 1] > 1 {
                items.append(.dot(position))
                spans.append((picks[position - 1] + 1)...(index - 1))
            }
            items.append(.letter(letters[index]))
            spans.append(index...index)
        }
        self.items = items
        self.spans = spans
    }

    /// Высота ряда без внешних отступов.
    var contentHeight: CGFloat { items.isEmpty ? 0 : CGFloat(items.count) * Self.pitch - 2 }

    /// Буква под точкой `y`, отсчитанной от верха первой строки. Выше ряда первая, ниже последняя.
    func letter(atY y: CGFloat) -> String? {
        guard !items.isEmpty else { return nil }
        let row = min(items.count - 1, max(0, Int((y / Self.pitch).rounded(.down))))
        let span = spans[row]
        let within = min(max((y - CGFloat(row) * Self.pitch) / Self.pitch, 0), 0.999)
        return letters[span.lowerBound + min(span.count - 1, Int(within * CGFloat(span.count)))]
    }
}

/// По какой высоте раскладывать полосу. Сворачивание большого заголовка растит полосу сверху, низ
/// остаётся: тогда раскладка не меняется, иначе под тем же пальцем оказывалась другая буква.
/// Новая раскладка, только когда полоса стала ниже или сдвинулся её низ (поворот, клавиатура),
/// и никогда под пальцем: пока палец на полосе, держится прежняя.
nonisolated struct AlphabetBarRegion: Equatable {
    /// Низ полосы в глобальных координатах и высота, по которой она разложена.
    var bottom: CGFloat = 0
    var height: CGFloat = 0

    func updated(bottom newBottom: CGFloat, height newHeight: CGFloat, isTouching: Bool) -> AlphabetBarRegion {
        guard !isTouching else { return self }
        if height <= 0 || abs(newBottom - bottom) > 0.5 || newHeight < height {
            return AlphabetBarRegion(bottom: newBottom, height: newHeight)
        }
        return self
    }
}
