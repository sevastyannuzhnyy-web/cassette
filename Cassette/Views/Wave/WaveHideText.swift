import Foundation

/// Тексты «Не в волну»: тосты меню и подписи списка «Не ставлю в волну» в Настройках.
nonisolated enum WaveHideText {
    /// «Исполнителя на неделю».
    static let weekDays = 7

    /// Первый исполнитель, как его показывает сервер (artistShow): «LL COOL J, Boyz II Men» → «LL COOL J».
    static func artistName(_ artist: String) -> String {
        let first = artist.range(of: #",|&| feat\.? | ft\.? | x |;|/"#, options: .regularExpression)
            .map { String(artist[..<$0.lowerBound]) } ?? artist
        let name = first.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? artist : name
    }

    /// Тост после выбора: «Больше не поставлю «Название»», «Больше не поставлю Артист», «Не поставлю Артист до 19 дек».
    static func toast(_ kind: WaveHideKind, track: WaveTrack, now: Date, calendar: Calendar = .current) -> String {
        switch kind {
        case .song:
            return "Больше не поставлю «\(WaveText.splitTitle(track.title).main)»"
        case .artist:
            return "Больше не поставлю \(artistName(track.artist))"
        case .artistWeek:
            let end = calendar.date(byAdding: .day, value: weekDays, to: now) ?? now
            return "Не поставлю \(artistName(track.artist)) до \(shortDate(end, calendar: calendar))"
        }
    }

    /// Срок исполнителя в списке: «навсегда» или «до 19 дек».
    static func until(_ until: TimeInterval?, calendar: Calendar = .current) -> String {
        guard let until else { return "навсегда" }
        let end = Date(timeIntervalSince1970: until)
        return "до \(shortDate(end, calendar: calendar))"
    }

    /// «19 дек»: день и месяц коротко, без точки сокращения.
    static func shortDate(_ date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "d MMM"
        return formatter.string(from: date).replacingOccurrences(of: ".", with: "")
    }
}
