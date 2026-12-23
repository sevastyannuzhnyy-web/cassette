// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

#if os(iOS)
import SwiftUI
import WidgetKit

/// Кнопка «Волна» для Пункта управления и экрана блокировки.
struct WaveControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetKind.waveControl) {
            ControlWidgetButton(action: ToggleWaveIntent()) {
                Label("Волна", systemImage: "waveform")
            }
        }
        .displayName("Волна")
        .description("Включает волну и ставит её на паузу.")
    }
}
#endif
