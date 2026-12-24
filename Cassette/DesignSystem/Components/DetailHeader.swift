// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

// The nav bar of the album, playlist and artist screens once their big title has scrolled under it:
// the title moves into the bar and a round «Слушать» takes the place of the first button. iOS only,
// the Mac has its own layout.

// MARK: - Scroll

/// Whether the big title has gone under the bar. The measurements are not observed, so scrolling
/// redraws the screen only when the answer changes.
@Observable
@MainActor
final class DetailHeaderScroll {
    private(set) var isCollapsed = false
    /// Extra room under a short list, see `room(...)`.
    private(set) var room: CGFloat = 0

    /// The title inside the scrolled content; null until measured.
    @ObservationIgnored var title: CGRect = .null { didSet { update() } }
    /// Bottom of the nav bar from the top of the scroll view.
    @ObservationIgnored var barBottom: CGFloat = 0 { didSet { update() } }
    @ObservationIgnored var offset: CGFloat = 0 { didSet { update() } }
    /// The rows, the whole scroll view with what the bars cover, and the bottom bars alone. None has
    /// `room` in it: measured with it, the room would feed its own measure and never settle.
    @ObservationIgnored var contentHeight: CGFloat = 0 { didSet { update() } }
    @ObservationIgnored var viewHeight: CGFloat = 0 { didSet { update() } }
    @ObservationIgnored var bottomInset: CGFloat = 0 { didSet { update() } }
    /// What `miniPlayerBottomMargin` adds under the rows.
    @ObservationIgnored var bottomMargin: CGFloat = 0 { didSet { update() } }

    /// How far the title comes back out before the bar lets go of it: a finger resting on the edge
    /// must not make the bar blink.
    nonisolated static let slack: CGFloat = 8

    nonisolated static func isCollapsed(titleBottom: CGFloat, barBottom: CGFloat, offset: CGFloat, was: Bool) -> Bool {
        let visible = titleBottom - offset - barBottom
        return was ? visible <= slack : visible <= 0
    }

    /// A list that ends while its title is halfway under the bar would rest with the name behind the
    /// buttons: this much more lets it reach the collapsed bar.
    nonisolated static func room(title: ClosedRange<CGFloat>, barBottom: CGFloat, end: CGFloat) -> CGFloat {
        let touches = title.lowerBound - barBottom, gone = title.upperBound - barBottom
        return end > touches && end < gone ? (gone - end).rounded(.up) : 0
    }

    private func update() {
        guard !title.isNull else { return }
        let next = Self.isCollapsed(titleBottom: title.maxY, barBottom: barBottom, offset: offset, was: isCollapsed)
        if next != isCollapsed { isCollapsed = next }
        let end = contentHeight + bottomInset + bottomMargin - viewHeight
        let room = Self.room(title: title.minY...title.maxY, barBottom: barBottom, end: end)
        if room != self.room { self.room = room }
    }
}

private nonisolated let detailHeaderSpace = "detailHeader"

extension View {
    /// On the big title.
    func detailHeaderTitle(_ scroll: DetailHeaderScroll) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .named(detailHeaderSpace)) } action: { scroll.title = $0 }
    }

    /// On the hero with that title, the first thing in the scrolled content.
    func detailHeaderHero() -> some View {
        coordinateSpace(.named(detailHeaderSpace))
    }

    /// On the ScrollView or List itself: around it a nested carousel could answer instead.
    func detailHeaderTracking(_ scroll: DetailHeaderScroll) -> some View {
        onScrollGeometryChange(for: CGFloat.self, of: \.contentOffset.y) { _, offset in scroll.offset = offset }
            #if os(iOS)
            .onScrollGeometryChange(for: CGFloat.self, of: \.contentSize.height) { _, height in scroll.contentHeight = height }
            .safeAreaPadding(.bottom, scroll.room)
            #endif
    }

    /// The page colour behind the bar, so the rows do not show through the title. Put it OUTSIDE
    /// `.ignoresSafeArea` of the scroll container: it measures the bars' insets.
    @ViewBuilder
    func detailHeaderBackdrop(_ scroll: DetailHeaderScroll, isCollapsed: Bool, color: Color) -> some View {
        #if os(iOS)
        onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { scroll.barBottom = $0 }
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { scroll.bottomInset = $0 }
            .onGeometryChange(for: CGFloat.self) { $0.size.height + $0.safeAreaInsets.top + $0.safeAreaInsets.bottom } action: {
                scroll.viewHeight = $0
            }
            .overlay(alignment: .top) {
                GeometryReader { proxy in
                    let bar = proxy.safeAreaInsets.top, height = bar + CassetteSpacing.m
                    LinearGradient(
                        stops: [
                            .init(color: color, location: 0),
                            .init(color: color, location: bar / height),
                            .init(color: color.opacity(0), location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: height)
                    .ignoresSafeArea(.container, edges: .top)
                }
                .opacity(isCollapsed ? 1 : 0)
                .animation(.easeInOut(duration: DetailHeaderMotion.title), value: isCollapsed)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        #else
        self
        #endif
    }
}

private enum DetailHeaderMotion {
    static let title: TimeInterval = 0.22
    static let button: TimeInterval = 0.2
}

// MARK: - What plays

/// Whose music the player is on. The queue does not remember where it came from, so this reads its songs.
nonisolated enum DetailPlaySource: Equatable {
    /// Most of the queue is the album: a playlist that passes by one of its songs is not.
    case album(id: String)
    /// The whole list is in the queue, in any order, with songs added around it.
    case playlist(songIds: [String])
    /// Most of the queue is the artist's: a wave that passes by one of their songs is not.
    case artist(id: String, albumIds: Set<String>)

    func isOn(current: DisplayableSong, queue: [DisplayableSong]) -> Bool {
        switch self {
        case .album(let id):
            return current.albumId == id && queue.count(where: { $0.albumId == id }) * 2 > queue.count
        case .playlist(let songIds):
            guard songIds.contains(current.id) else { return false }
            return Set(songIds).isSubset(of: queue.map(\.id))
        case .artist(let id, let albumIds):
            // A guest's song on the artist's album is part of «all of the artist» too.
            func isTheirs(_ song: DisplayableSong) -> Bool {
                song.artistId == id || song.albumId.map(albumIds.contains) == true
            }
            return isTheirs(current) && queue.count(where: isTheirs) * 2 > queue.count
        }
    }
}

nonisolated enum DetailPlayStatus: Equatable {
    /// Something else is on, or nothing: a tap starts this one over.
    case stopped
    case loading, playing, paused

    /// `isWave`: the wave is on. It may play this very song, but «Слушать» here is about the album.
    @MainActor
    static func of(_ source: DetailPlaySource, in player: PlayerState, isWave: Bool = false) -> DetailPlayStatus {
        guard !isWave, !player.isLiveStream, let current = player.currentTrack,
              source.isOn(current: current, queue: player.queue) else { return .stopped }
        switch player.playbackState {
        case .playing: return .playing
        case .loading: return .loading
        // A restored song that cannot play offline has nothing to resume.
        case .paused: return player.isPlaybackAvailable ? .paused : .stopped
        case .idle, .error: return .stopped
        }
    }
}

extension DetailPlayStatus {
    /// `play.isDisabled` (nothing to play, a download running) is about starting; what plays can be paused.
    func isBlocked(startDisabled: Bool) -> Bool { startDisabled && self == .stopped }
}

/// «Слушать» of the screen, as its big button has it.
struct DetailHeaderPlay {
    let source: DetailPlaySource
    let isDisabled: Bool
    let isStarting: Bool
    let start: () async -> Void
}

// MARK: - Bar

/// The title and the first button of the bar. `resting` is what stands in that button's place while the
/// big title is in sight.
struct DetailHeaderToolbar<Resting: View>: ToolbarContent {
    let isCollapsed: Bool
    let title: String
    let subtitle: String?
    let theme: PlaylistTheme
    let play: DetailHeaderPlay
    @ViewBuilder let resting: Resting

    var body: some ToolbarContent {
        #if os(iOS)
        ToolbarItem(placement: .principal) {
            DetailHeaderTitle(isCollapsed: isCollapsed, title: title, subtitle: subtitle, theme: theme)
        }
        let slot = ToolbarItem(placement: .primaryAction) {
            DetailHeaderSlot(isCollapsed: isCollapsed, theme: theme, play: play) { resting }
        }
        // The white disc is its own surface, and an empty slot must not leave a drop of glass.
        if #available(iOS 26.0, *) {
            slot.sharedBackgroundVisibility(isCollapsed || Resting.self == EmptyView.self ? .hidden : .automatic)
        } else {
            slot
        }
        #else
        ToolbarItem(placement: .primaryAction) { resting }
        #endif
    }
}

#if os(iOS)
private struct DetailHeaderTitle: View {
    let isCollapsed: Bool
    let title: String
    let subtitle: String?
    let theme: PlaylistTheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: title)
                .font(.headline)
                .foregroundStyle(theme.contentColor)
            if let subtitle {
                Text(verbatim: subtitle)
                    .font(.cassetteCaption)
                    .foregroundStyle(theme.secondaryContentColor)
            }
        }
        .lineLimit(1)
        // The bar keeps its height.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        // The bar centres a title at its ideal width: an ideal wider than any bar keeps a short name on the left.
        .frame(minWidth: 0, idealWidth: 2000, maxWidth: .infinity, alignment: .leading)
        .opacity(isCollapsed ? 1 : 0)
        .offset(y: isCollapsed || reduceMotion ? 0 : 8)
        .animation(.easeInOut(duration: DetailHeaderMotion.title), value: isCollapsed)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityHidden(!isCollapsed)
    }
}

private struct DetailHeaderSlot<Resting: View>: View {
    let isCollapsed: Bool
    let theme: PlaylistTheme
    let play: DetailHeaderPlay
    @ViewBuilder let resting: Resting
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            // In or out of the tree, not faded: a bar item keeps a view hidden from accessibility reachable.
            if isCollapsed {
                DetailHeaderPlayButton(theme: theme, play: play)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.7).combined(with: .opacity))
            } else {
                resting
                    .transition(.opacity)
            }
        }
        .frame(minWidth: 44, minHeight: 44)
        .animation(.easeInOut(duration: DetailHeaderMotion.button), value: isCollapsed)
    }
}

private struct DetailHeaderPlayButton: View {
    let theme: PlaylistTheme
    let play: DetailHeaderPlay
    @Environment(\.appContainer) private var container
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let status = container.map { DetailPlayStatus.of(play.source, in: $0.playerState, isWave: $0.waveModel.isPlayingWave) } ?? .stopped
        let isStarting = play.isStarting || status == .loading
        let isBlocked = status.isBlocked(startDisabled: play.isDisabled)
        // Waiting for sound: a spinner in the glyph's place; a tap still pauses.
        let spins = isStarting || (status == .playing && container?.playerState.isBuffering == true)
        let colors = CassetteColors.heroButtonVariant(on: theme.dominantColor, colorScheme: colorScheme)
        Button {
            HapticFeedback.medium.trigger()
            Task { await tap(status) }
        } label: {
            Image(systemName: status == .playing ? "pause.fill" : "play.fill")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(colors.foreground)
                .opacity(spins ? 0 : 1)
                .overlay { if spins { ProgressView().tint(colors.foreground) } }
                .frame(width: 44, height: 44)
                .background(colors.background.opacity(isBlocked ? 0.4 : 1), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isBlocked || isStarting)
        .accessibilityLabel(status == .playing ? "Pause" : "Play")
    }

    private func tap(_ status: DetailPlayStatus) async {
        // The origin tag only labels audio-session diagnostic lines.
        await PlaybackCommandOrigin.$current.withValue(.ui) {
            switch status {
            case .playing: await container?.playerService.pause()
            case .paused: await container?.playerService.resume()
            case .stopped: await play.start()
            case .loading: break
            }
        }
    }
}
#endif
