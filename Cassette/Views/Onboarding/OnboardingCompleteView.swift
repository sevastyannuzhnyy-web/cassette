// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

struct OnboardingCompleteView: View {
    let onComplete: () -> Void

    @State private var appeared = false
    @State private var transitioning = false

    var body: some View {
        ZStack {
            CassetteColors.backgroundPrimary.ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()

                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 80))
                    .foregroundStyle(CassetteColors.accent)
                    .onboardingEntrance(appeared, scale: 0.3)

                Spacer().frame(height: CassetteSpacing.xxxxl)

                VStack(spacing: CassetteSpacing.m) {
                    Text("You're all set.")
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .foregroundStyle(CassetteColors.textPrimary)
                        .multilineTextAlignment(.center)
                        .onboardingEntrance(appeared, delay: 0.2, offset: 24)

                    Text("Your library is waiting.\nTime to press play.")
                        .font(.system(.body, design: .rounded))
                        .foregroundStyle(CassetteColors.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .onboardingEntrance(appeared, delay: 0.3, offset: 24)

                    Text("You can adjust everything anytime in Settings.")
                        .font(.system(.footnote, design: .rounded))
                        .foregroundStyle(CassetteColors.textTertiary)
                        .multilineTextAlignment(.center)
                        .onboardingEntrance(appeared, delay: 0.4, offset: 24)
                }
                .padding(.horizontal, CassetteSpacing.xxxl)

                Spacer()

                Button {
                    startTransition()
                } label: {
                    Text("Start Listening")
                        .font(.system(.body, design: .rounded, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(CassetteColors.accent)
                .padding(.horizontal, CassetteSpacing.xxxl)
                .padding(.bottom, CassetteSpacing.xxxl)
                .onboardingEntrance(appeared, delay: 0.5, offset: 30)
            }

            // Fade to the app background, fully opaque before handoff to the main app
            CassetteColors.backgroundPrimary
                .ignoresSafeArea()
                .opacity(transitioning ? 1 : 0)
                .animation(.easeInOut(duration: 0.4), value: transitioning)
                .allowsHitTesting(false)
        }
        .onAppear { appeared = true }
    }

    private func startTransition() {
        transitioning = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            onComplete()
        }
    }
}
