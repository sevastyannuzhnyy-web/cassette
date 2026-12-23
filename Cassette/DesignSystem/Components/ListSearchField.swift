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
            .background(SearchFieldBacking())
        #else
        self
        #endif
    }
}

#if os(iOS)
/// Подложка под полем поиска: в плейлисте оно лежит поверх обложки, и на прозрачном стекле подсказку
/// не прочесть. `backgroundColor` поля система сбрасывает, поэтому свой слой внутри него.
private struct SearchFieldBacking: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) { controller.install() }

    final class Controller: UIViewController {
        private let backing = UIView()

        override func viewDidLoad() {
            super.viewDidLoad()
            view.isUserInteractionEnabled = false
            backing.isUserInteractionEnabled = false
            backing.backgroundColor = .systemGray5.withAlphaComponent(0.85)
            backing.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            if #available(iOS 26.0, *) {
                backing.cornerConfiguration = .capsule()
            } else {
                backing.layer.cornerRadius = 10
            }
        }

        override func viewIsAppearing(_ animated: Bool) {
            super.viewIsAppearing(animated)
            install()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            install()
        }

        func install() {
            var owner = parent
            while let current = owner, current.navigationItem.searchController == nil { owner = current.parent }
            guard let field = owner?.navigationItem.searchController?.searchBar.searchTextField,
                  backing.superview !== field else { return }
            backing.frame = field.bounds
            field.insertSubview(backing, at: 0)
        }
    }
}
#endif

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
