// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

/// Uniform empty-state placeholder for list and search screens.
///
/// Usage examples:
/// ```swift
/// EmptyStateView(systemImage: "music.mic", title: "No Artists")
/// EmptyStateView(error: error) { Task { await vm.load() } }
/// ```
/// The title alone should do: a subtitle is for the rare case where the reader has to act on it.
struct EmptyStateView: View {
    struct Action {
        let label: LocalizedStringKey
        let handler: () -> Void
    }

    let systemImage: String
    let title: LocalizedStringKey
    var subtitle: LocalizedStringKey? = nil
    var action: Action? = nil
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: CassetteSpacing.l) {
            // At accessibility sizes the words need the room the icon takes.
            if !typeSize.isAccessibilitySize {
                Image(systemName: systemImage)
                    .font(.system(size: 48, weight: .light))
                    .foregroundStyle(.secondary)
                    // Decorative: VoiceOver would read the symbol's name, the title says it all.
                    .accessibilityHidden(true)
            }

            VStack(spacing: CassetteSpacing.s) {
                Text(title)
                    .font(.cassetteSectionTitle)
                    .multilineTextAlignment(.center)
                if let subtitle {
                    Text(subtitle)
                        .font(.cassetteBody)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: typeSize.isAccessibilitySize ? nil : 280)
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            if let action {
                Button(action.label, action: action.handler)
                    .buttonStyle(.borderedProminent)
                    .tint(Color.cassetteAccent)
            }
        }
        .padding(typeSize.isAccessibilitySize ? CassetteSpacing.l : CassetteSpacing.xxxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Errors

extension EmptyStateView {
    /// What happened and one button. The advice shows only where Retry can't help and the reader has to do it.
    init(error: UserFacingError, retry: @escaping () -> Void) {
        self.init(
            systemImage: "exclamationmark.triangle",
            title: LocalizedStringKey(error.errorDescription ?? ""),
            subtitle: error.recoverySuggestion.map { LocalizedStringKey($0) },
            action: error.retryAction(retry)
        )
    }
}

// MARK: - Retry

extension UserFacingError {
    /// A Retry action for this error, or `nil` when another attempt cannot change the answer.
    ///
    /// Offering Retry on an error the server has already settled — "I don't implement that",
    /// "you're not allowed" — is a promise the app can't keep: the same request fails the same
    /// way and nothing says why. Let the message stand on its own instead.
    func retryAction(_ handler: @escaping () -> Void) -> EmptyStateView.Action? {
        guard isRetryable else { return nil }
        return .init(label: "Retry", handler: handler)
    }
}

#Preview("With action") {
    EmptyStateView(
        systemImage: "magnifyingglass",
        title: "No Results",
        action: .init(label: "Clear") {}
    )
}

#Preview("Minimal") {
    EmptyStateView(systemImage: "arrow.down.circle", title: "No Downloads")
        .preferredColorScheme(.dark)
}
