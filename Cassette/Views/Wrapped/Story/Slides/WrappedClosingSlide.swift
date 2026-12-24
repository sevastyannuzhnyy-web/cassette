// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

/// Последний экран истории: карточка года целиком, под ней крестик и «Поделиться».
/// Стоит над слоем жестов: тапы мимо кнопок проходят сквозь него и листают историю.
struct WrappedClosingSlide: View {
    let model: WrappedShareCardModel
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let controlHeight: CGFloat = 50
    private static let errorHeight: CGFloat = 28

    private var isFailed: Bool {
        if case .failed = model.phase { return true }
        return false
    }

    var body: some View {
        GeometryReader { proxy in
            let below = Self.controlHeight + CassetteSpacing.l * 2 + (isFailed ? Self.errorHeight : 0)
            let scale = Self.cardScale(in: proxy.size, below: below)
            VStack(spacing: 0) {
                card(scale: scale)
                Spacer(minLength: CassetteSpacing.l)
                    .frame(maxHeight: 88)
                if isFailed {
                    Text(verbatim: "Не удалось собрать картинку")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(height: Self.errorHeight, alignment: .top)
                }
                controls
                    .frame(width: WrappedShareCardView.size.width * max(scale, 0.8))
            }
            .padding(.top, CassetteSpacing.s)
            .padding(.bottom, CassetteSpacing.l)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .frame(idealWidth: 392, maxWidth: .infinity, idealHeight: 740, maxHeight: .infinity)
        .background {
            Color(hex: "#0C0C0D")
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// Карточка целиком: по ширине с полями 16, по высоте над кнопками; на iPad и маке не больше 1,25.
    static func cardScale(in size: CGSize, below: CGFloat) -> CGFloat {
        let width = (size.width - CassetteSpacing.l * 2) / WrappedShareCardView.size.width
        let height = (size.height - CassetteSpacing.s - below) / WrappedShareCardView.size.height
        return max(0.1, min(width, height, 1.25))
    }

    private func card(scale: CGFloat) -> some View {
        let size = WrappedShareCardView.size
        return model.card
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: size.width * scale, height: size.height * scale, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: CassetteCornerRadius.hero, style: .continuous))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: model.card.cover != nil)
            .allowsHitTesting(false)
    }

    private var controls: some View {
        HStack(spacing: CassetteSpacing.m) {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white)
                    .cassetteGlassButton(size: CassetteHitTarget.minimum)
                    .contentShape(Circle())
            }
            .accessibilityLabel(Text(verbatim: "Закрыть"))

            shareButton
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var shareButton: some View {
        switch model.phase {
        case .preparing:
            shareLabel("Готовим картинку") { ProgressView().controlSize(.small).tint(.black) }
                .opacity(0.7)
                .accessibilityElement(children: .combine)
        case .ready(let image):
            ShareLink(item: image, preview: SharePreview(Text(verbatim: image.title), image: image)) {
                shareLabel("Поделиться") { Image(systemName: "square.and.arrow.up") }
            }
        case .failed:
            Button {
                Task { await model.prepare() }
            } label: {
                shareLabel("Повторить") { Image(systemName: "arrow.clockwise") }
            }
        }
    }

    private func shareLabel(_ title: String, @ViewBuilder icon: () -> some View) -> some View {
        HStack(spacing: CassetteSpacing.s) {
            icon()
            Text(verbatim: title)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .font(.headline)
        .foregroundStyle(.black)
        .frame(maxWidth: .infinity)
        .frame(height: Self.controlHeight)
        .background(.white, in: Capsule())
        .contentShape(Capsule())
    }
}
