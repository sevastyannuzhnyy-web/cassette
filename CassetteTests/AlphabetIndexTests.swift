// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Testing
import Foundation
import SwiftSonic
@testable import Cassette

/// Полоса букв и разделы «Исполнителей»: кириллица в своих буквах, «#» только для цифр и знаков.
@Suite("Alphabet index — Latin, Cyrillic, #")
struct AlphabetIndexTests {

    private func artist(_ name: String) -> ArtistID3 { ArtistID3(id: name, name: name) }

    @Test("русские имена в своих буквах, цифры в #")
    func letters() {
        #expect(AlphabetIndex.letter(of: "Агата Кристи") == "А")
        #expect(AlphabetIndex.letter(of: "Баста") == "Б")
        #expect(AlphabetIndex.letter(of: "80purppp") == "#")
        #expect(AlphabetIndex.letter(of: "90s Forever") == "#")
        #expect(AlphabetIndex.letter(of: "Ёлка") == "Е")
        #expect(AlphabetIndex.letter(of: "Йорш") == "Й")
        #expect(AlphabetIndex.letter(of: "édith piaf") == "E")
        #expect(AlphabetIndex.letter(of: "") == "#")
        #expect(AlphabetIndex.letter(of: "!!!") == "#")
    }

    @Test("латинская A и кириллическая А разные буквы")
    func lookalikesStayApart() {
        let latin = AlphabetIndex.letter(of: "ABBA")
        let cyrillic = AlphabetIndex.letter(of: "Ария")
        #expect(latin == "A")
        #expect(cyrillic == "\u{0410}")
        #expect(latin != cyrillic)
        #expect(AlphabetIndex.letter(of: "Pink Floyd") != AlphabetIndex.letter(of: "Руки Вверх"))
    }

    @Test("полоса: латиница, затем кириллица, затем #")
    func barOrder() {
        let letters: Set<String> = ["#", "Б", "Z", "\u{0410}", "A", "Я"]
        #expect(AlphabetIndex.ordered(letters) == ["A", "Z", "\u{0410}", "Б", "Я", "#"])
    }

    @Test("разделы собираются на телефоне: кириллица из # сервера, X Y Z раздельно")
    func sectionsFromServerGroups() {
        let server = [
            ArtistIndex(name: "#", artist: ["80purppp", "90s Forever", "Агата Кристи", "Ария", "Баста"].map(artist)),
            ArtistIndex(name: "B", artist: ["Björk", "The Beatles"].map(artist)),
            ArtistIndex(name: "X-Z", artist: ["Xzibit", "Yello", "Zaz"].map(artist)),
        ]
        let sections = AlphabetIndex.artistSections(from: server)
        #expect(sections.map(\.letter) == ["B", "X", "Y", "Z", "\u{0410}", "Б", "#"])
        #expect(sections.first { $0.letter == "\u{0410}" }?.artists.map(\.name) == ["Агата Кристи", "Ария"])
        #expect(sections.first { $0.letter == "Б" }?.artists.map(\.name) == ["Баста"])
        #expect(sections.first { $0.letter == "#" }?.artists.map(\.name) == ["80purppp", "90s Forever"])
    }

    @Test("The Beatles лежит в B, как у сервера с ignoredArticles")
    func articleFollowsServer() {
        let server = [
            ArtistIndex(name: "B", artist: ["The Beatles", "Blur"].map(artist)),
            ArtistIndex(name: "T", artist: ["The The", "Tool"].map(artist)),
        ]
        let sections = AlphabetIndex.artistSections(from: server)
        #expect(sections.first { $0.letter == "B" }?.artists.map(\.name) == ["The Beatles", "Blur"])
        // Сервер артикль не снял («The The» в T): и мы не снимаем.
        #expect(sections.first { $0.letter == "T" }?.artists.map(\.name) == ["The The", "Tool"])
    }

    @Test("ё рядом с е, внутри раздела localizedStandardCompare")
    func yoSitsWithYe() {
        let server = [ArtistIndex(name: "#", artist: ["Ёлка", "Жуки", "Ежи", "Елена"].map(artist))]
        let sections = AlphabetIndex.artistSections(from: server)
        #expect(sections.map(\.letter) == ["Е", "Ж"])
        #expect(sections[0].artists.map(\.name) == ["Ежи", "Елена", "Ёлка"])
    }

    @Test("0, 1 и 10000 исполнителей")
    func sizes() {
        #expect(AlphabetIndex.artistSections(from: []).isEmpty)
        let one = AlphabetIndex.artistSections(from: [ArtistIndex(name: "#", artist: [artist("Баста")])])
        #expect(one.map(\.letter) == ["Б"])

        let alphabet = Array("ABCXYZАБВЯ0")
        let many = (0..<10_000).map { artist("\(alphabet[$0 % alphabet.count])\($0)") }
        let sections = AlphabetIndex.artistSections(from: [ArtistIndex(name: "#", artist: many)])
        #expect(sections.reduce(0) { $0 + $1.artists.count } == 10_000)
        for section in sections {
            #expect(section.artists.allSatisfy { AlphabetIndex.letter(of: $0.name) == section.letter })
        }
        #expect(sections.count == alphabet.count)
    }

    @Test("Песни и альбомы берут ту же букву: первая строка на «Б»")
    func sameRuleForFlatLists() {
        struct Row: Identifiable { let id: Int; let title: String }
        let rows = [Row(id: 0, title: "Animals"), Row(id: 1, title: "Баста 40"), Row(id: 2, title: "Белый")]
        #expect(rows.availableAlphabetLetters(keyPath: \.title) == ["A", "Б"])
        #expect(firstAlphabetItemID(forLetter: "Б", in: rows, keyPath: \.title) == 1)
    }
}

/// Раскладка полосы: все буквы, когда влезают; точки и пересчёт касания, когда нет.
@Suite("Alphabet bar layout")
struct AlphabetBarLayoutTests {

    private let latin = (0..<26).map { String(UnicodeScalar(UInt8(65 + $0))) }
    private let cyrillic = (0..<32).map { String(UnicodeScalar(0x0410 + $0)!) }
    private var all: [String] { latin + cyrillic + ["#"] }

    @Test("влезает: буква на строку, касание по строкам")
    func fits() {
        let letters = Array(latin.prefix(10))
        let layout = AlphabetBarLayout(letters: letters, height: 400)
        #expect(layout.items == letters.map(AlphabetBarLayout.Item.letter))
        #expect(layout.letter(atY: 0) == "A")
        #expect(layout.letter(atY: AlphabetBarLayout.pitch * 3 + 5) == "D")
        #expect(layout.letter(atY: -40) == "A")
        #expect(layout.letter(atY: 10_000) == "J")
    }

    @Test("не влезает: ряд сжат точками и помещается по высоте")
    func compresses() {
        let height: CGFloat = 300
        let layout = AlphabetBarLayout(letters: all, height: height)
        #expect(layout.items.count < all.count)
        #expect(layout.contentHeight <= height)
        #expect(layout.items.first == .letter("A"))
        #expect(layout.items.last == .letter("#"))
        #expect(layout.items.contains { if case .dot = $0 { true } else { false } })
        // Две точки подряд или буква без соседей-точек ряд не ломают: точки только между буквами.
        for (index, item) in layout.items.enumerated() where index > 0 {
            if case .dot = item, case .dot = layout.items[index - 1] { Issue.record("две точки подряд") }
        }
    }

    @Test("сжатый ряд: проведение сверху вниз проходит все буквы по порядку")
    func compressedSweepReachesEveryLetter() {
        let layout = AlphabetBarLayout(letters: all, height: 300)
        var reached: [String] = []
        var y: CGFloat = 0
        while y < layout.contentHeight + 2 {
            if let letter = layout.letter(atY: y), reached.last != letter { reached.append(letter) }
            y += 0.25
        }
        #expect(reached == all)
    }

    @Test("XXL и маленький экран: совсем мало места всё равно первая и последняя буква")
    func tinyHeight() {
        let layout = AlphabetBarLayout(letters: all, height: 40)
        #expect(layout.items.first == .letter("A"))
        #expect(layout.items.last == .letter("#"))
        #expect(layout.letter(atY: 0) == "A")
        #expect(layout.letter(atY: layout.contentHeight) == "#")
    }

    @Test("пустой список: ни строк, ни буквы")
    func empty() {
        let layout = AlphabetBarLayout(letters: [], height: 300)
        #expect(layout.items.isEmpty)
        #expect(layout.letter(atY: 10) == nil)
    }
}

/// Высота раскладки полосы: свернувшийся заголовок и палец на полосе буквы не перекладывают.
@Suite("Alphabet bar region")
struct AlphabetBarRegionTests {
    private var letters: [String] {
        let latin: [String] = (0..<26).map { String(UnicodeScalar(UInt8(65 + $0))) }
        let cyrillic: [String] = (0..<32).map { String(UnicodeScalar(0x0410 + $0)!) }
        return latin + cyrillic + ["#"]
    }

    @Test("заголовок свернулся (полоса выросла сверху, низ тот же): раскладка и буква под пальцем те же")
    func headerCollapseKeepsLayout() {
        let start = AlphabetBarRegion().updated(bottom: 800, height: 536, isTouching: false)
        let collapsed = start.updated(bottom: 800, height: 608, isTouching: false)
        #expect(collapsed == start)
        // Палец в той же точке экрана: от низа полосы на том же расстоянии.
        let before = AlphabetBarLayout(letters: letters, height: start.height)
        let after = AlphabetBarLayout(letters: letters, height: collapsed.height)
        let fingerFromBottom: CGFloat = 200
        #expect(after == before)
        #expect(after.letter(atY: after.contentHeight - fingerFromBottom) == before.letter(atY: before.contentHeight - fingerFromBottom))
    }

    @Test("полоса стала ниже: раскладка пересчитана, чтобы влезть")
    func shrinkRelayouts() {
        let region = AlphabetBarRegion().updated(bottom: 800, height: 608, isTouching: false)
            .updated(bottom: 800, height: 536, isTouching: false)
        #expect(region.height == 536)
    }

    @Test("сдвинулся низ (поворот, клавиатура): новая высота, даже если больше")
    func bottomMoveRelayouts() {
        let region = AlphabetBarRegion().updated(bottom: 800, height: 300, isTouching: false)
            .updated(bottom: 1000, height: 700, isTouching: false)
        #expect(region == AlphabetBarRegion(bottom: 1000, height: 700))
    }

    @Test("палец на полосе: ничего не меняется до отпускания, потом пересчёт")
    func frozenWhileTouching() {
        let start = AlphabetBarRegion().updated(bottom: 800, height: 608, isTouching: false)
        let during = start.updated(bottom: 800, height: 536, isTouching: true)
        #expect(during == start)
        #expect(during.updated(bottom: 800, height: 536, isTouching: false).height == 536)
    }
}
