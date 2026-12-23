// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation
import SwiftSonic
import Testing
@testable import Cassette

@Suite("Поиск внутри Любимого и плейлиста")
struct ListSearchTests {
    private func song(_ id: String, _ title: String, artist: String? = nil, album: String? = nil) throws -> DisplayableSong {
        var json: [String: Any] = ["id": id, "title": title]
        json["artist"] = artist
        json["album"] = album
        return DisplayableSong(from: try JSONDecoder().decode(Song.self, from: JSONSerialization.data(withJSONObject: json)))
    }

    private func list() throws -> [DisplayableSong] {
        [
            try song("a", "Звёзды", artist: "Кино", album: "Группа крови"),
            try song("b", "Aimé", artist: "Beyoncé", album: "Lemonade"),
            try song("c", "Группа крови", artist: "Кино", album: "Группа крови"),
            try song("d", "Intro"),
        ]
    }

    private func found(_ query: String) throws -> [String] {
        ListSearch(query).rows(try list()).map(\.element.id)
    }

    @Test("Находит по названию, исполнителю и альбому")
    func fields() throws {
        #expect(try found("intro") == ["d"])
        #expect(try found("кино") == ["a", "c"])
        #expect(try found("lemon") == ["b"])
    }

    @Test("Регистр, диакритика, «ё» и лишние пробелы не мешают")
    func folding() throws {
        #expect(try found("ЗВЕЗДЫ") == ["a"])
        #expect(try found("  beyonce ") == ["b"])
    }

    @Test("Слова запроса могут стоять в разных полях")
    func wordsAcrossFields() throws {
        #expect(try found("кино звезды") == ["a"])
        #expect(try found("кино intro").isEmpty)
    }

    @Test("Пустой запрос показывает весь список")
    func emptyQuery() throws {
        #expect(try found("   ") == ["a", "b", "c", "d"])
        #expect(ListSearch("  ").isActive == false)
    }

    @Test("Найденная строка помнит место в полном списке: тап и удаление бьют по той же песне")
    func keepsFullIndex() throws {
        let songs = try list()
        let rows = ListSearch("кино").rows(songs)
        #expect(rows.map(\.offset) == [0, 2])
        #expect(rows.allSatisfy { songs[$0.offset].id == $0.element.id })
        #expect(ListSearch.fullOffsets(IndexSet([0, 1]), in: rows) == [2, 0])
    }
}
