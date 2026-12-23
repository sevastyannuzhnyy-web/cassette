// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation

/// Поиск по уже загруженному списку: каждое слово запроса есть в одном из полей.
nonisolated struct ListSearch {
    private let words: [String]

    init(_ query: String) {
        words = SearchLayout.normalized(query).split(separator: " ").map(String.init)
    }

    var isActive: Bool { !words.isEmpty }

    func matches(_ fields: String?...) -> Bool {
        guard isActive else { return true }
        let text = SearchLayout.normalized(fields.compactMap(\.self).joined(separator: " "))
        return words.allSatisfy { text.contains($0) }
    }

    /// Найденные песни с местом в ПОЛНОМ списке: по нему играют, убирают и нумеруют строки.
    func rows(_ songs: [DisplayableSong]) -> [(offset: Int, element: DisplayableSong)] {
        Array(songs.enumerated()).filter { matches($0.element.title, $0.element.artist, $0.element.albumName) }
    }

    /// Места строк на экране → места в полном списке, с конца, чтобы удаление не сдвигало следующие.
    static func fullOffsets(_ shown: IndexSet, in rows: [(offset: Int, element: DisplayableSong)]) -> [Int] {
        shown.sorted(by: >).map { rows[$0].offset }
    }
}
