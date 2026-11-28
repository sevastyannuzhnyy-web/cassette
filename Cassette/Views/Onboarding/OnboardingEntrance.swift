// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

/// Staggered entrance shared by the onboarding screens: a soft fade with a short rise or
/// grow, no spring overshoot. With Reduce Motion only the fade remains.
private struct OnboardingEntrance: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let appeared: Bool
    let delay: Double
    let offset: CGFloat
    let scale: CGFloat

    func body(content: Content) -> some View {
        let settled = appeared || reduceMotion
        content
            .scaleEffect(settled ? 1 : scale)
            .offset(y: settled ? 0 : offset)
            .opacity(appeared ? 1 : 0)
            .animation(.smooth(duration: 0.5).delay(delay), value: appeared)
    }
}

extension View {
    func onboardingEntrance(_ appeared: Bool, delay: Double = 0, offset: CGFloat = 0, scale: CGFloat = 1) -> some View {
        modifier(OnboardingEntrance(appeared: appeared, delay: delay, offset: offset, scale: scale))
    }
}
