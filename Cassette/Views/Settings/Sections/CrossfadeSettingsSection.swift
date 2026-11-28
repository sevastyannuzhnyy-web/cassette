// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

struct CrossfadeSettingsSection: View {
    @Environment(\.appContainer) private var container

    var body: some View {
        let cf = container?.crossfadeSettings
        let duration = cf?.duration ?? 0

        Section("Crossfade") {
            Stepper(
                value: Binding(
                    get: { cf?.duration ?? 0 },
                    set: { newVal in
                        cf?.duration = newVal
                        Task { await container?.playerService.crossfadeSettingsDidChange() }
                    }
                ),
                in: 0...5,
                step: 0.5
            ) {
                // Label as the row's direct label keeps icon and title on the list's columns.
                Label {
                    HStack {
                        Text("Duration")
                        Spacer()
                        Text(crossfadeDurationLabel(duration))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .font(.body.weight(.medium))
                    }
                } icon: {
                    SettingsIcon(systemImage: "waveform.and.magnifyingglass", color: .teal)
                }
            }

            if duration > 0 {
                Toggle(isOn: Binding(
                    get: { cf?.disableForGapless ?? true },
                    set: { newVal in
                        cf?.disableForGapless = newVal
                        Task { await container?.playerService.crossfadeSettingsDidChange() }
                    }
                )) {
                    Label {
                        Text("Disable for gapless albums")
                    } icon: {
                        SettingsIcon(systemImage: "music.note.list", color: .teal)
                    }
                }
            }
        }
        // The gapless row slides in instead of popping when crossfade turns on or off.
        .animation(.smooth(duration: 0.25), value: duration > 0)
    }

    private func crossfadeDurationLabel(_ seconds: Double) -> String {
        seconds == 0 ? "Выкл." : "\(String(format: "%.1f", seconds)) с"
    }
}
