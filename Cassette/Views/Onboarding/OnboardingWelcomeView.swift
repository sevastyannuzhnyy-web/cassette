// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI
#if os(iOS)
import UIKit
#endif

struct OnboardingWelcomeView: View {
    let onServerConnected: () -> Void

    @Environment(\.appContainer) private var container
    @State private var viewModel: OnboardingViewModel?
    @State private var showingServerForm = false
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            CassetteColors.backgroundPrimary.ignoresSafeArea()

            // The launch-screen mark starts exactly where the launch screen left it, at the centre
            // of the safe area, then rises to sit above the text.
            ZStack(alignment: Alignment(horizontal: .center, vertical: heroSettled ? .center : .launchMark)) {
                Color.clear
                VStack(spacing: CassetteSpacing.xxxxl) {
                    Image("LaunchScreen")
                        .accessibilityHidden(true)
                        .alignmentGuide(.launchMark) { $0[VerticalAlignment.center] }

                    VStack(spacing: CassetteSpacing.m) {
                        Text("Your music.\nYour rules.")
                            .font(.system(.largeTitle, design: .rounded, weight: .bold))
                            .foregroundStyle(CassetteColors.textPrimary)
                            .multilineTextAlignment(.center)
                            .lineSpacing(4)
                            .minimumScaleFactor(0.7)
                            .onboardingEntrance(appeared, delay: 0.25, offset: 24)

                        Text("Your library from your own server")
                            .font(.system(.body, design: .rounded))
                            .foregroundStyle(CassetteColors.textSecondary)
                            .multilineTextAlignment(.center)
                            .lineSpacing(3)
                            .onboardingEntrance(appeared, delay: 0.3, offset: 24)
                    }
                    .padding(.horizontal, CassetteSpacing.xxxl)
                }
            }
            .animation(.smooth(duration: 0.6).delay(0.1), value: heroSettled)
            .overlay(alignment: .bottom) {
                getStartedButton
                    .padding(.horizontal, CassetteSpacing.xxxl)
                    .padding(.bottom, CassetteSpacing.xxxl)
                    .onboardingEntrance(appeared, delay: 0.4, offset: 30)
            }
        }
        .onAppear {
            guard viewModel == nil, let container else { return }
            viewModel = OnboardingViewModel(serverService: container.serverService)
            appeared = true
        }
        .onChange(of: container?.serverState.activeServer != nil) { _, connected in
            if connected { showingServerForm = false }
        }
        .sheet(isPresented: $showingServerForm, onDismiss: {
            if container?.serverState.activeServer != nil {
                onServerConnected()
            }
        }) {
            if let viewModel {
                NavigationStack {
                    ServerFormView(viewModel: viewModel)
                }
            }
        }
    }

    private var heroSettled: Bool { appeared || reduceMotion }

    private var getStartedButton: some View {
        Button {
            triggerHaptic()
            showingServerForm = true
        } label: {
            Text("Get Started")
                .font(.system(.body, design: .rounded, weight: .semibold))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .tint(CassetteColors.accent)
        .disabled(viewModel == nil)
    }

    private func triggerHaptic() {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif
    }
}

private extension VerticalAlignment {
    /// The mark's centre: aligns it to the middle of the screen while the welcome text is still hidden.
    enum LaunchMark: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat { context[VerticalAlignment.center] }
    }
    static let launchMark = VerticalAlignment(LaunchMark.self)
}
