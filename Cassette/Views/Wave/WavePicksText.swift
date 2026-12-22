import Foundation

/// Тексты подборки и одно правило названия песни для мини-плеера, плашки курса и подзаголовков.
/// Без SwiftUI и платформы, чтобы тесты шли на маке.
nonisolated enum WavePicksText {
    /// Хвосты переизданий («(2011 Remaster)», « - Remastered 2009») в строке не нужны.
    /// Live, Dub, ремикс и другие версии — другая запись, они остаются.
    static func clean(_ title: String) -> String {
        let cleaned = title
            .replacingOccurrences(of: #"\s*[\(\[][^\)\]]*remaster[^\)\]]*[\)\]]"#, with: "",
                                  options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s+-\s+[^-]*remaster.*$"#, with: "",
                                  options: [.regularExpression, .caseInsensitive])
        return cleaned.isEmpty ? title : cleaned
    }

    /// Причина в строке подборки после артиста. Длинное имя плейлиста режется внутри кавычек, чтобы причина
    /// влезала целиком; nil у любимого с причиной «Любимое»: это уже говорит звезда.
    static func reason(_ reason: String, loved: Bool) -> String? {
        if reason.isEmpty || (loved && reason == "Любимое") { return nil }
        let prefix = "Из «", suffix = "»"
        guard reason.hasPrefix(prefix), reason.hasSuffix(suffix), reason.count > prefix.count + suffix.count else {
            return reason
        }
        let name = reason.dropFirst(prefix.count).dropLast(suffix.count)
        guard name.count > 12 else { return reason }
        var cut = name.prefix(11)
        while let last = cut.last, last.isWhitespace || ":,.;-".contains(last) { cut = cut.dropLast() }
        return "\(prefix)\(cut)…\(suffix)"
    }

    /// Подпись курса «от «название»» (с сервера целиком) с чистым названием внутри кавычек.
    static func course(_ label: String) -> String {
        guard let open = label.range(of: "«"), let close = label.range(of: "»", options: .backwards),
              open.upperBound <= close.lowerBound,
              label[..<open.lowerBound].trimmingCharacters(in: .whitespaces).lowercased() == "от"
        else { return label }
        return label[..<open.upperBound] + clean(String(label[open.upperBound..<close.lowerBound])) + label[close.lowerBound...]
    }
}
