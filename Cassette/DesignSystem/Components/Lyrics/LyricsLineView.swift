// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

/// Single lyric line with Apple Music-style tiered blur, opacity, and scale.
/// Distance from `currentIndex` drives how much each visual effect is applied.
struct LyricsLineView: View {
    let value: String
    /// Sits inside the line, so it fades, blurs, scales and seeks together with it.
    var translation: String?
    var showsTranslation = false
    let index: Int
    let currentIndex: Int?
    let isSynced: Bool
    let isTappable: Bool
    let onTap: () -> Void

    private var distance: Int {
        guard let currentIndex else { return 0 }
        return abs(index - currentIndex)
    }

    private var blurRadius: CGFloat {
        guard isSynced, currentIndex != nil else { return 0 }
        switch distance {
        case 0: return 0
        case 1: return 1.5
        case 2: return 3.5
        default: return 6
        }
    }

    private var opacity: Double {
        guard isSynced, currentIndex != nil else { return 1.0 }
        switch distance {
        case 0: return 1.0
        case 1: return 0.7
        case 2: return 0.4
        default: return 0.25
        }
    }

    private var scale: CGFloat {
        guard isSynced, currentIndex != nil else { return 1.0 }
        return distance == 0 ? 1.05 : 1.0
    }

    private var lineFont: Font {
        .system(.title, design: .rounded, weight: .bold)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .font(lineFont)
                .foregroundStyle(.white.opacity(opacity))
            RevealLayout(progress: showsTranslation ? 1 : 0) {
                if let translation {
                    Text(verbatim: translation)
                        .font(.cassetteLyricsTranslation)
                        .lineSpacing(2)
                        .foregroundStyle(.white.opacity(0.72 * opacity))
                        .padding(.top, 6)
                }
            }
            .clipped()
            .opacity(showsTranslation ? 1 : 0)
            .accessibilityHidden(!showsTranslation)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .blur(radius: blurRadius)
        .scaleEffect(scale, anchor: .leading)
        .animation(.easeInOut(duration: 0.25), value: currentIndex)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .onTapGesture {
            if isTappable { onTap() }
        }
    }
}

/// Unfolds its content from zero height. A real layout on every frame, unlike an inserted view, which
/// takes its full height at once: the scroll position can follow the growth.
private struct RevealLayout: Layout {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(proposal) ?? .zero
        return CGSize(width: size.width, height: size.height * progress)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}
