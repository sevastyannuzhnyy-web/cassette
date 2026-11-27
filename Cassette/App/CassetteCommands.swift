// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

#if os(macOS)
import SwiftUI

struct CassetteCommands: Commands {
    /// Passed in rather than read from the environment: a `Commands` body sits outside the
    /// view hierarchy, so it has no `appContainer`. Same shape as `CassetteSettingsScene`.
    let container: AppContainer?

    /// Seeking is meaningless without a track, and impossible on a live stream.
    private var seekUnavailable: Bool {
        guard let state = container?.playerState else { return true }
        return state.currentTrack == nil || state.isLiveStream
    }

    var body: some Commands {
        CommandMenu("Playback") {
            Button("Play / Pause") {
                NotificationCenter.default.post(name: .cassetteTogglePlayPause, object: nil)
            }
            .keyboardShortcut(.space, modifiers: [])

            Divider()

            Button("Next Track") {
                NotificationCenter.default.post(name: .cassetteSkipNext, object: nil)
            }
            .keyboardShortcut(.rightArrow, modifiers: [])

            Button("Previous Track") {
                NotificationCenter.default.post(name: .cassetteSkipPrevious, object: nil)
            }
            .keyboardShortcut(.leftArrow, modifiers: [])

            Button("Skip Back 10 Seconds") {
                NotificationCenter.default.post(name: .cassetteSeekBackward, object: nil)
            }
            .keyboardShortcut(.leftArrow, modifiers: .option)
            .disabled(seekUnavailable)

            Button("Skip Forward 10 Seconds") {
                NotificationCenter.default.post(name: .cassetteSeekForward, object: nil)
            }
            .keyboardShortcut(.rightArrow, modifiers: .option)
            .disabled(seekUnavailable)

            Divider()

            Button("Toggle Shuffle") {
                NotificationCenter.default.post(name: .cassetteToggleShuffle, object: nil)
            }
            .keyboardShortcut("s", modifiers: .command)

            Button("Toggle Repeat") {
                NotificationCenter.default.post(name: .cassetteToggleRepeat, object: nil)
            }
            .keyboardShortcut("r", modifiers: .command)

            Button("Toggle Favorite") {
                NotificationCenter.default.post(name: .cassetteToggleFavorite, object: nil)
            }
            .keyboardShortcut("l", modifiers: .command)
            .disabled(container?.playerState.currentTrack == nil)

            Divider()

            Button("Show Queue") {
                NotificationCenter.default.post(name: .cassetteToggleQueue, object: nil)
            }
            .keyboardShortcut("e", modifiers: .command)
        }

        CommandGroup(after: .toolbar) {
            Button("Search") {
                NotificationCenter.default.post(name: .cassetteFocusSearch, object: nil)
            }
            .keyboardShortcut("f", modifiers: .command)

            Divider()

            // ⌃⌘S, как «Показать боковое меню» в macOS (⌘⇧S в мак-приложениях — «Сохранить как»).
            Button(isRailExpanded ? "Только иконки" : "Показать названия") {
                NotificationCenter.default.post(name: .cassetteToggleRail, object: nil)
            }
            .keyboardShortcut("s", modifiers: [.control, .command])

            Divider()

            ForEach(SidebarSection.allCases) { section in
                sectionButton(section)
            }
        }
    }

    /// Тот же ключ, что у рейки в RootViewMacOS: подпись пункта меню следует за её состоянием.
    @AppStorage(RailState.expandedKey) private var isRailExpanded = false

    @ViewBuilder
    private func sectionButton(_ section: SidebarSection) -> some View {
        let button = Button(section.displayLabel) {
            NotificationCenter.default.post(
                name: .cassetteSelectSection,
                object: nil,
                userInfo: ["section": section.rawValue]
            )
        }
        if let digit = section.shortcutDigit {
            button.keyboardShortcut(KeyEquivalent(digit), modifiers: .command)
        } else {
            button
        }
    }
}
#endif
