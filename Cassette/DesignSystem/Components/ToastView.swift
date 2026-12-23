// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

// MARK: - Toast view

struct ToastView: View {
    let toast: ToastService.Toast
    /// Действие тоста («Вернуть»): настоящая кнопка, чтобы её видели VoiceOver и AXPress.
    var onAction: () -> Void = {}
    /// Край, от которого тост въезжает: снизу, а на Волне мака сверху.
    var edge: Edge = .bottom
    /// Фокус VoiceOver пришёл на тост (true) или ушёл: пока он там, тост не уходит.
    var onFocus: (Bool) -> Void = { _ in }

    private enum Part: Hashable { case message, action }
    @AccessibilityFocusState private var focus: Part?
    @Environment(\.dynamicTypeSize) private var typeSize

    /// На крупном шрифте текстовая кнопка встаёт под сообщение: в одной строке с ней слова рвутся по слогам.
    private var stacksAction: Bool {
        guard typeSize.isAccessibilitySize, let action = toast.action else { return false }
        if case .navigateToPlaylist = action { return false }
        return true
    }

    var body: some View {
        HStack(spacing: CassetteSpacing.s) {
            leading

            let layout = stacksAction
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: CassetteSpacing.xs))
                : AnyLayout(HStackLayout(spacing: CassetteSpacing.s))
            layout {
                VStack(alignment: .leading, spacing: 1) {
                    // С «Вернуть» человек должен узнать песню целиком: до двух строк, а не многоточие.
                    Text(LocalizedStringKey(toast.message))
                        .font(.cassetteCellTitle)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : (toast.action == nil ? 1 : 2))
                    if let subtitle = toast.subtitle {
                        Text(LocalizedStringKey(subtitle))
                            .font(.cassetteCaption)
                            .foregroundStyle(.secondary)
                            .cassetteSubtitleLines()
                    }
                }
                .multilineTextAlignment(.leading)
                .accessibilityElement(children: .combine)
                .accessibilityFocused($focus, equals: .message)

                // Chevron only when the toast is tappable (e.g. add-to-playlist → opens the playlist);
                // an undo toast names its action instead.
                switch toast.action {
                case .navigateToPlaylist:
                    Image(systemName: "chevron.forward")
                        .font(.cassetteCaption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.leading, CassetteSpacing.s)
                case .restorePin, .undoDislike, .undoWaveHide:
                    actionButton("Вернуть")
                case .playCourseNow:
                    actionButton("Включить сейчас")
                case nil:
                    EmptyView()
                }
            }
        }
        .padding(.horizontal, CassetteSpacing.m)
        .padding(.vertical, CassetteSpacing.s)
        .background(
            RoundedRectangle(cornerRadius: CassetteCornerRadius.large)
                .fill(.regularMaterial)
        )
        .shadow(radius: 8, y: 2)
        .padding(.horizontal, CassetteSpacing.l)
        .transition(.move(edge: edge).combined(with: .opacity))
        .onChange(of: focus != nil) { _, focused in onFocus(focused) }
    }

    private func actionButton(_ title: String) -> some View {
        Button(action: onAction) {
            Text(verbatim: title)
                .font(.cassetteCaption.weight(.semibold))
                .foregroundStyle(Color.cassetteAccent)
                .fixedSize()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, stacksAction ? 0 : CassetteSpacing.s)
        .accessibilityFocused($focus, equals: .action)
    }

    /// Leading element: the cover thumbnail (Apple-Music pill) when the toast carries a `coverArtId`,
    /// otherwise the style icon so plain confirmations (e.g. "Pinned to Home") keep their look.
    @ViewBuilder
    private var leading: some View {
        if let coverArtId = toast.coverArtId {
            CoverArtView(id: coverArtId, size: 120)
                .frame(width: 34, height: 34)
                .clipShape(RoundedRectangle(cornerRadius: CassetteCornerRadius.standard))
        } else {
            Image(systemName: toast.style.systemImage)
                .foregroundStyle(toast.style.tint)
        }
    }
}

// MARK: - Overlay modifier

/// Экран просит показывать тосты сверху и сообщает высоту полосы тулбара. Так делает Волна мака:
/// внизу у неё прогресс и поле ввода, а полосы плеера, над которой тост стоит обычно, там нет.
struct ToastTopBandKey: PreferenceKey {
    static let defaultValue: CGFloat? = nil
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
        value = value ?? nextValue()
    }
}

/// iPhone: внизу экрана сплошь кнопки (плеер волны: громкость и ряд «Текст песни», AirPlay, очередь):
/// тост встаёт сверху, под строкой состояния, где только обложка.
struct ToastAtTopKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

struct ToastOverlay: ViewModifier {
    @Environment(ToastService.self) private var toastService
    @Environment(\.appContainer) private var container
    @State private var topBand: CGFloat?
    @State private var atTop = false
    @State private var overlayId = UUID()

    /// Тост этого оверлея: только у верхнего (ToastService.overlays).
    private var shown: ToastService.Toast? {
        toastService.overlays.last == overlayId ? toastService.current : nil
    }

    /// Mirrors MainTabView.hasTrack — true while the mini player bar is on screen.
    private var miniPlayerVisible: Bool {
        container?.playerState.currentTrack != nil || container?.playerState.isLiveStream == true
    }

    /// Bottom inset so the toast floats just above the mini player when it is shown, otherwise just
    /// above the tab bar / home indicator. Tunable if the gap needs nudging on device.
    ///
    /// macOS takes the clearance unconditionally: unlike the iOS mini player, BottomPlayerBar is
    /// mounted whether or not anything is playing, so a toast that dropped to the small inset
    /// while idle would sit under it.
    private var bottomInset: CGFloat {
        #if os(iOS)
        return miniPlayerVisible ? CassetteSpacing.miniPlayerBottomMargin + CassetteSpacing.xxxl : CassetteSpacing.l
        #else
        CassetteMacOSLayout.playerBarReservedHeight + CassetteSpacing.s
        #endif
    }

    func body(content: Content) -> some View {
        content
            .onPreferenceChange(ToastTopBandKey.self) { topBand = $0 }
            .onPreferenceChange(ToastAtTopKey.self) { atTop = $0 }
            .overlay(alignment: .bottom) {
                if topBand == nil, !atTop, let toast = shown {
                    pill(toast, edge: .bottom)
                        .padding(.bottom, bottomInset)
                }
            }
            .overlay(alignment: .top) {
                if let band = topBand, let toast = shown {
                    // Простой тост встаёт в полосу тулбара, где ничего не закрывает. С действием —
                    // сразу под ней: клики в полосе тулбара забирает окно, «Вернуть» бы не нажималось.
                    Group {
                        if toast.action == nil {
                            pill(toast, edge: .top).frame(height: band)
                        } else {
                            pill(toast, edge: .top).padding(.top, band + CassetteSpacing.xs)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    // Отсчёт от верха окна: полоса тулбара входит в safe area контента.
                    .ignoresSafeArea(.container, edges: .top)
                } else if atTop, let toast = shown {
                    pill(toast, edge: .top)
                        .padding(.top, CassetteSpacing.s)
                }
            }
            .animation(.smooth(duration: 0.4), value: shown)
            .onAppear { toastService.attachOverlay(overlayId) }
            .onDisappear { toastService.detachOverlay(overlayId) }
    }

    private func pill(_ toast: ToastService.Toast, edge: Edge) -> some View {
        ToastView(toast: toast, onAction: { handleTap(toast) }, edge: edge,
                  onFocus: { toastService.hold($0) })
            .id(toast.id)
            // Only tappable toasts intercept touches; plain ones stay non-interactive so
            // taps pass through to the content underneath (unchanged behaviour).
            .allowsHitTesting(toast.action != nil)
            .onTapGesture { handleTap(toast) }
    }

    /// Resolves a tappable toast: dismiss it, then navigate via the existing notification pattern
    /// (same path as `.cassetteNavigateToArtist`) — no new navigation channel is introduced.
    private func handleTap(_ toast: ToastService.Toast) {
        guard let action = toast.action else { return }
        toastService.dismiss()
        switch action {
        case let .navigateToPlaylist(id, name, coverArtId):
            postNavigateToPlaylist(playlistId: id, name: name, coverArtId: coverArtId)
        case let .restorePin(snapshot):
            PinActions.restore(snapshot, container: container)
        case .undoDislike:
            Task { await container?.waveModel.undoDislike() }
        case let .undoWaveHide(target):
            Task { await container?.waveModel.undoHide(target) }
        case let .playCourseNow(trackId):
            Task { await container?.waveModel.playCourseNow(trackId: trackId) }
        }
    }
}

extension View {
    func toastOverlay() -> some View {
        modifier(ToastOverlay())
    }
}
