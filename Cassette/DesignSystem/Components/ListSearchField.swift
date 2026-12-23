// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

extension View {
    /// Поле под заголовком, спрятанное до потягивания вниз. На маке его место в панели занято общим
    /// поиском, там экран ставит `ListSearchField`.
    func listSearch(_ text: Binding<String>, prompt: String) -> some View {
        #if os(iOS)
        searchable(text: text, placement: .navigationBarDrawer(displayMode: .automatic), prompt: Text(verbatim: prompt))
            .autocorrectionDisabled()
        #else
        self
        #endif
    }
}

#if os(macOS)
struct ListSearchField: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
        TextField(text: $text, prompt: Text(verbatim: prompt)) { Text(verbatim: prompt) }
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .frame(maxWidth: 240)
            .onExitCommand { text = "" }
    }
}
#endif

/// «Ничего не нашлось» строкой списка.
struct NothingFoundRow: View {
    var body: some View {
        ContentUnavailableView("No results", systemImage: "magnifyingglass")
            .frame(maxWidth: .infinity)
            .listRowSeparator(.hidden)
    }
}
