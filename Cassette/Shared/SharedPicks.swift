// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation

/// Песня подборки «Что включить?» для виджета: строка списка и всё, чем её включить без приложения.
/// Never rename fields — UserDefaults persists JSON between app and widget processes.
nonisolated struct SharedPick: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let title: String
    /// Название без хвоста «Remastered», как на экране подборки.
    let shownTitle: String
    let artist: String
    let album: String
    let albumID: String
    /// Filename relative to SharedStorage.coverArtCacheDirectory.
    let coverArtFilename: String?
    let duration: Int
    let loved: Bool
}

/// Подборка «Что включить?» в app group.
/// Never rename fields — UserDefaults persists JSON between app and widget processes.
nonisolated struct SharedPicks: Codable, Hashable, Sendable {
    /// Чья подборка: песни другого сервера не показываются.
    let serverKey: String
    let builtAt: Date
    let items: [SharedPick]

    static let rowCount = 3
    static let staleAfter: TimeInterval = 6 * 3600

    func isStale(at date: Date) -> Bool { date.timeIntervalSince(builtAt) >= Self.staleAfter }

    /// Тройка номер `page` по кругу; песен меньше трёх — все, без повторов.
    func rows(page: Int) -> [SharedPick] {
        (0..<min(Self.rowCount, items.count)).map { items[(page * Self.rowCount + $0) % items.count] }
    }

    /// Другие треки есть, только когда песен больше, чем строк.
    var hasMore: Bool { items.count > Self.rowCount }

    // MARK: - Хранение

    static func load(from defaults: UserDefaults = SharedStorage.defaults) -> SharedPicks? {
        defaults.data(forKey: SharedStorageKey.picks.rawValue).flatMap { try? JSONDecoder().decode(Self.self, from: $0) }
    }

    static func page(in defaults: UserDefaults = SharedStorage.defaults) -> Int {
        max(0, defaults.integer(forKey: SharedStorageKey.picksPage.rawValue))
    }

    static func turnPage(in defaults: UserDefaults = SharedStorage.defaults) {
        defaults.set(page(in: defaults) + 1, forKey: SharedStorageKey.picksPage.rawValue)
    }

    // MARK: - Время

    /// «Вторник, день»: те же части суток, что у `WavePicksText.moment` (его в виджете нет, сверяет тест).
    static func moment(_ date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEEE"
        let day = formatter.string(from: date)
        let part = switch calendar.component(.hour, from: date) {
        case 5..<12: "утро"
        case 12..<18: "день"
        case 18..<23: "вечер"
        default: "ночь"
        }
        return day.prefix(1).uppercased() + day.dropFirst() + ", " + part
    }

    /// Когда виджет меняется сам за ближайшие сутки: новый день, часть суток, подборка устарела.
    static func timelineDates(from now: Date, builtAt: Date?, calendar: Calendar = .current) -> [Date] {
        let turns = [0, 5, 12, 18, 23].compactMap {
            calendar.nextDate(after: now, matching: DateComponents(hour: $0, minute: 0, second: 0), matchingPolicy: .nextTime)
        }
        let stale = builtAt.map { [$0.addingTimeInterval(staleAfter)] } ?? []
        let ahead = Set(turns + stale).filter { $0 > now && $0 <= now.addingTimeInterval(24 * 3600) }
        return [now] + ahead.sorted()
    }
}
