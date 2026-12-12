// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation

extension Int {
    /// «5 прослушиваний»: число со словом в нужной форме. Формы ru (one/few/many/other)
    /// лежат в каталоге под ключом «%lld <plural>», например «%lld plays».
    func plural(_ singular: String, _ plural: String) -> String {
        let format = Bundle.main.localizedString(forKey: "%lld \(plural)", value: nil, table: nil)
        return String.localizedStringWithFormat(format, self)
    }

    /// Слово без числа в форме для этого числа: 1 минута, 3 минуты, 5 минут, 11 минут.
    nonisolated func ruForm(_ one: String, _ few: String, _ many: String) -> String {
        let n = abs(self) % 100
        if (11...14).contains(n) { return many }
        switch n % 10 {
        case 1: return one
        case 2...4: return few
        default: return many
        }
    }
}
