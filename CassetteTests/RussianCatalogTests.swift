// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation
import Testing
@testable import Cassette

/// Интерфейс только на русском: у каждого ключа каталога есть русское значение,
/// а приложение отдаёт русский при любом языке системы.
@Suite("Русский каталог")
struct RussianCatalogTests {

    nonisolated private static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    nonisolated private static let catalogs = [
        "Cassette/Localizable.xcstrings",
        "fr.mathieu-dubart.CassetteWidgets/Localizable.xcstrings",
    ]

    nonisolated private static func load(_ path: String) throws -> [String: Any] {
        let data = try Data(contentsOf: root.appending(path: path))
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test(arguments: catalogs)
    func everyKeyHasRussian(_ path: String) throws {
        let catalog = try Self.load(path)
        #expect(catalog["sourceLanguage"] as? String == "ru")
        let strings = try #require(catalog["strings"] as? [String: [String: Any]])
        #expect(!strings.isEmpty)
        var missing: [String] = []
        var extraLanguages: Set<String> = []
        for (key, entry) in strings {
            let localizations = entry["localizations"] as? [String: Any] ?? [:]
            extraLanguages.formUnion(localizations.keys.filter { $0 != "ru" })
            guard let ru = localizations["ru"] as? [String: Any] else {
                missing.append(key)
                continue
            }
            if let unit = ru["stringUnit"] as? [String: Any] {
                // Пустой ключ (Text("")) пустым и остаётся.
                if (unit["value"] as? String ?? "").isEmpty && !key.isEmpty { missing.append(key) }
            } else if let plural = (ru["variations"] as? [String: Any])?["plural"] as? [String: Any] {
                // Русскому нужны все три формы, иначе «5 песня».
                if !["one", "few", "many"].allSatisfy({ plural[$0] != nil }) { missing.append(key) }
            } else {
                missing.append(key)
            }
        }
        #expect(missing.isEmpty, "Нет русского: \(missing.sorted())")
        #expect(extraLanguages.isEmpty, "Лишние языки: \(extraLanguages.sorted())")
    }

    @Test func appResolvesToRussianOnly() {
        #expect(Set(Bundle.main.preferredLocalizations) == ["ru"])
        #expect(String(localized: "Library") == "Медиатека")
    }

    @Test(arguments: [
        (1, "1 прослушивание"), (2, "2 прослушивания"), (5, "5 прослушиваний"),
        (11, "11 прослушиваний"), (21, "21 прослушивание"), (24, "24 прослушивания"),
    ])
    func pluralFormsFromCatalog(_ count: Int, _ expected: String) {
        #expect(count.plural("play", "plays") == expected)
    }

    @Test func ruFormRule() {
        #expect(1.ruForm("песня", "песни", "песен") == "песня")
        #expect(3.ruForm("песня", "песни", "песен") == "песни")
        #expect(11.ruForm("песня", "песни", "песен") == "песен")
        #expect(14.ruForm("песня", "песни", "песен") == "песен")
        #expect(22.ruForm("песня", "песни", "песен") == "песни")
        #expect(105.ruForm("песня", "песни", "песен") == "песен")
    }
}
