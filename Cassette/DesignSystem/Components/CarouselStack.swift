// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

/// Row of cards inside a horizontal scroll. At accessibility sizes captions differ in line count, and a
/// lazy stack takes its height from the first cards and clips a taller one that comes later, so there the
/// stack is a plain one.
struct CarouselStack<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            HStack(alignment: .top, spacing: CassetteSpacing.s) { content }
        } else {
            LazyHStack(spacing: CassetteSpacing.s) { content }
        }
    }
}
