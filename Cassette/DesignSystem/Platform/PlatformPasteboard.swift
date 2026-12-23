// Cassette
// Copyright (C) 2026 Mathieu Dubart
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.

#if os(iOS)
import UIKit
import UniformTypeIdentifiers
#elseif os(macOS)
import AppKit
#endif

/// Cross-platform clipboard abstraction.
/// Mirrors the PlatformImage pattern: one call site, two platform implementations.
nonisolated enum PlatformPasteboard {
    /// Copies `string` to the system clipboard.
    static func copy(_ string: String) {
        #if os(iOS)
        UIPasteboard.general.string = string
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
        #endif
    }

    /// Copies a secret: it stays on this device and leaves the clipboard after a minute.
    /// macOS has no expiry, so there the item is only marked concealed for clipboard managers.
    static func copySecret(_ string: String) {
        #if os(iOS)
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: string]],
            options: [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(60)]
        )
        #elseif os(macOS)
        copy(string)
        NSPasteboard.general.setString("", forType: .init("org.nspasteboard.ConcealedType"))
        #endif
    }
}
