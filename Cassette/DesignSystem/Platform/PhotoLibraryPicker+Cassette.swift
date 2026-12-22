// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

#if os(iOS)
import OSLog
import PhotosUI
import SwiftUI

extension View {
    /// The system photo picker — a sheet that swipes down, no library permission prompt — handing
    /// back the picked image.
    func cassettePhotoLibraryPicker(isPresented: Binding<Bool>, onPick: @escaping (UIImage) -> Void) -> some View {
        modifier(PhotoLibraryPickerModifier(isPresented: isPresented, onPick: onPick))
    }
}

private struct PhotoLibraryPickerModifier: ViewModifier {
    @Binding var isPresented: Bool
    let onPick: (UIImage) -> Void
    @State private var selection: PhotosPickerItem?

    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: $isPresented, selection: $selection, matching: .images)
            .task(id: selection) {
                guard let item = selection else { return }
                // Cleared so picking the same photo again is still a change.
                defer { selection = nil }
                do {
                    guard let data = try await item.loadTransferable(type: Data.self),
                          let image = UIImage(data: data) else {
                        Logger.ui.error("Photo picker: the picked item is not a readable image")
                        return
                    }
                    onPick(image)
                } catch {
                    Logger.ui.error("Photo picker: loading the picked image failed: \(error.logText, privacy: .public)")
                }
            }
    }
}
#endif
