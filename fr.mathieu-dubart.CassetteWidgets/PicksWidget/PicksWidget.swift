// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

#if os(iOS)
import AppIntents
import SwiftUI
import WidgetKit

struct PicksWidget: Widget {
    let kind = WidgetKind.picks

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PicksProvider()) { entry in
            PicksWidgetView(entry: entry)
        }
        .configurationDisplayName("Что включить?")
        .description("Три трека под время суток. Нажми, и дальше пойдёт волна.")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}

/// Следующая тройка. Обычный интент: идёт в процессе виджета, приложение не запускает, сеть не нужна.
struct NextPicksIntent: AppIntent {
    static let title: LocalizedStringResource = "Другие треки"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        SharedPicks.turnPage()
        return .result()
    }
}
#endif
