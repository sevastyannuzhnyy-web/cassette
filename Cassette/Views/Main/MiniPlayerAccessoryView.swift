// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI
import SwiftSonic

struct MiniPlayerAccessoryView: View {
    @Binding var showingFullPlayer: Bool
    @Environment(\.appContainer) private var container
    @Environment(\.colorScheme) private var colorScheme
    @Environment(ToastService.self) private var toasts: ToastService?
    @Environment(DominantColorExtractor.self) private var colorExtractor: DominantColorExtractor?
    @Environment(ArtworkImageCache.self) private var artworkCache: ArtworkImageCache?
    @State private var dragOffset: CGFloat = 0
    @State private var isAnimatingSwipe = false
    /// The bar has left after a swipe and comes back once the player has switched tracks.
    @State private var awaitingTrack = false
    /// From a swipe's exit until the bar is back: the song swaps off screen, without its own transition.
    @State private var barIsAway = false
    /// A swipe sends the bar a full width away, so no edge of the old song stays in the capsule.
    @State private var barWidth: CGFloat = 400
    /// The cover on the bar. Switched only once the new image is at hand, so the new cover never enters empty.
    @State private var shownCover: (id: String, image: PlatformImage?)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let swipeThreshold: CGFloat = 100
    private let velocityThreshold: CGFloat = 200

    // System-adaptive content colours so they read on the accessory's translucent glass over ANY backdrop
    // (dark on the light Home, light in dark mode) — an explicit black/white can't track what's behind it.
    private var typoColor: Color { .primary }
    private var typoSecondaryColor: Color { .secondary }

    var body: some View {
        if let playerState = container?.playerState {
            if #available(macOS 26.0, iOS 26.0, *) {
                MiniPlayerPlacementReader { isInline in
                    playerContent(playerState, isInline: isInline)
                }
                .environment(\.colorScheme, colorScheme)
            } else {
                playerContent(playerState, isInline: false)
                    .environment(\.colorScheme, colorScheme)
            }
        }
    }

    @ViewBuilder
    private func playerContent(_ playerState: PlayerState, isInline: Bool) -> some View {
        let isLiveStream = playerState.isLiveStream
        let coverArtId = coverId(of: playerState)
        let title = isLiveStream ? (playerState.currentRadio?.name ?? "") : (playerState.currentTrack.map { WavePicksText.clean($0.title) } ?? "")
        let artist: String? = isLiveStream ? String(localized: "Live Radio") : playerState.currentTrack?.artist
        let audioFormat: String? = isLiveStream ? nil : playerState.currentTrack?.audioFormat
        let isPlaying = playerState.playbackState == .playing
        let isAvailable = playerState.isPlaybackAvailable
        let song = TrackChange(tag: isLiveStream ? "radio-\(playerState.currentRadio?.id ?? "")" : playerState.currentTrack?.id ?? "",
                               barIsAway: barIsAway, reduceMotion: reduceMotion)
        let cover = shownCover ?? (coverArtId, nil)

        Group {
            if isInline {
                inlineBar(song: song, cover: cover, title: title, artist: artist, audioFormat: audioFormat, isPlaying: isPlaying, isAvailable: isAvailable, isLiveStream: isLiveStream)
            } else {
                expandedBar(playerState: playerState, song: song, cover: cover, title: title, artist: artist, audioFormat: audioFormat, isPlaying: isPlaying, isAvailable: isAvailable, isLiveStream: isLiveStream)
            }
        }
        // Высоту капсулы держит система: крупнее две строки срезаются сверху и снизу.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { barWidth = $0 }
        .offset(x: dragOffset)
        .opacity(1.0 - min(Double(abs(dragOffset)) / 200.0, 0.4))
        .contentShape(Rectangle())
        .onTapGesture { showingFullPlayer = true }
        .gesture(isAvailable && !isLiveStream ? swipeSkipGesture : nil)
        .onChange(of: playerState.currentTrack?.id) { _, _ in enterAfterSwipe(switched: true) }
        // The full player opens in the cover's colour from its first frame (WaveRoomPalette.initial), so the
        // colour is worked out here, from the thumb this bar already holds in RAM — no extra request.
        .task(id: coverArtId) {
            let loaded = await loadCover(coverArtId)
            guard !Task.isCancelled else { return }
            shownCover = loaded
            guard !coverArtId.isEmpty, !isLiveStream, let colorExtractor, let artworkCache else { return }
            _ = await colorExtractor.resolveColor(for: coverArtId, artworkCache: artworkCache, tier: .thumb)
        }
    }

    private func inlineBar(song: TrackChange, cover: (id: String, image: PlatformImage?), title: String, artist: String?, audioFormat: String?, isPlaying: Bool, isAvailable: Bool, isLiveStream: Bool) -> some View {
        HStack(spacing: CassetteSpacing.m) {
            CoverArtCard(id: cover.id, size: 36, initialImage: cover.image)
                .opacity(isAvailable ? 1.0 : 0.5)
                .changing(with: song.cover(cover.id))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.cassetteCaption)
                    .fontWeight(.semibold)
                    .foregroundStyle(typoColor)
                    .lineLimit(1)
                if !isAvailable {
                    Text("Reconnect to resume")
                        .font(.cassetteCaption)
                        .foregroundStyle(typoSecondaryColor)
                        .lineLimit(1)
                } else {
                    HStack(spacing: CassetteSpacing.xs) {
                        if let artist {
                            Text(artist)
                                .font(.cassetteCaption)
                                .foregroundStyle(typoSecondaryColor)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .changing(with: song)
            .modifier(NowPlayingLabel(title: title, artist: artist))
            Spacer(minLength: 0)
            // Зона 44 выходит за строку, не раздвигая её.
            playPauseButton(isPlaying: isPlaying, isAvailable: isAvailable)
                .frame(height: 36)
        }
        .padding(.horizontal, CassetteSpacing.m)
        .padding(.vertical, CassetteSpacing.s)
    }

    private func expandedBar(playerState: PlayerState, song: TrackChange, cover: (id: String, image: PlatformImage?), title: String, artist: String?, audioFormat: String?, isPlaying: Bool, isAvailable: Bool, isLiveStream: Bool) -> some View {
        // While the full player covers the mini bar, skip reading position — that read is what drives the
        // capsule's per-tick (500ms) re-render, and the capsule is off-screen so its value can't be seen.
        // The `||` short-circuits before touching playerState.position when showingFullPlayer is true.
        let progress = showingFullPlayer || playerState.duration <= 0
            ? 0.0
            : playerState.position / playerState.duration
        return VStack(spacing: 0) {
            HStack(alignment: .center, spacing: CassetteSpacing.m) {
                CoverArtCard(id: cover.id, size: 36, initialImage: cover.image)
                    .opacity(isAvailable ? 1.0 : 0.5)
                    .changing(with: song.cover(cover.id))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.cassetteCellTitle)
                        .foregroundStyle(typoColor)
                        .lineLimit(1)
                    if !isAvailable {
                        Text("Reconnect to resume")
                            .font(.cassetteCaption)
                            .foregroundStyle(typoSecondaryColor)
                            .lineLimit(1)
                    } else {
                        HStack(spacing: CassetteSpacing.xs) {
                            if let artist {
                                Text(artist)
                                    .font(.cassetteCaption)
                                    .foregroundStyle(typoSecondaryColor)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
                .changing(with: song)
                .modifier(NowPlayingLabel(title: title, artist: artist))

                Spacer(minLength: 0)

                // Зоны нажатия 44 вплотную: центры значков на прежнем расстоянии, промах между ними
                // попадает в кнопку, а не открывает плеер. Строка остаётся в 36, зона выходит за неё.
                HStack(spacing: 0) {
                    playPauseButton(isPlaying: isPlaying, isAvailable: isAvailable)
                    if isAvailable && !isLiveStream {
                        Button {
                            HapticFeedback.light.trigger()
                            Task { await skip(next: true) }
                        } label: {
                            Image(systemName: "forward.fill")
                                .font(.title3)
                                .foregroundStyle(typoColor)
                                .frame(width: 36, height: 36)
                                .cassetteHitTarget()
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Skip to next")
                    }
                }
                .frame(height: 36)
            }
            .padding(.horizontal, CassetteSpacing.l)
            .padding(.vertical, CassetteSpacing.m)

            if isLiveStream {
                HStack(spacing: CassetteSpacing.xs) {
                    Circle().fill(Color.red).frame(width: 6, height: 6)
                    Text("LIVE")
                        .font(.caption2)
                        .fontWeight(.bold)
                        .foregroundStyle(.red)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, CassetteSpacing.l)
                .frame(height: 3)
                .accessibilityHidden(true)
            } else {
                GeometryReader { geo in
                    Capsule()
                        .fill(isAvailable ? Color.cassetteAccent : Color.secondary.opacity(0.3))
                        .frame(width: geo.size.width * CGFloat(progress), height: 3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 3)
                // Waiting for sound: the bar stands, so it dims rather than look like a frozen song.
                .opacity(playerState.isBuffering ? 0.4 : 1)
                .animation(.easeInOut(duration: 0.2), value: playerState.isBuffering)
                .accessibilityHidden(true)
            }
        }
    }

    private func playPauseButton(isPlaying: Bool, isAvailable: Bool) -> some View {
        let isBuffering = container?.playerState.isBuffering == true
        return Button {
            HapticFeedback.medium.trigger()
            Task {
                // The origin tag only labels audio-session diagnostic lines.
                await PlaybackCommandOrigin.$current.withValue(.ui) {
                    if isPlaying {
                        await container?.playerService.pause()
                    } else {
                        await container?.playerService.resume()
                    }
                }
            }
        } label: {
            // Fixed box: play.fill and pause.fill differ in width, so the skip button would shift on toggle.
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.title3)
                .foregroundStyle(typoColor)
                .opacity(isAvailable ? 1.0 : 0.3)
                // Waiting for sound: a spinner in the glyph's place; a tap still pauses.
                .opacity(isBuffering ? 0 : 1)
                .overlay { if isBuffering { ProgressView().tint(typoColor) } }
                .frame(width: 36, height: 36)
                .cassetteHitTarget()
        }
        .buttonStyle(.borderless)
        .disabled(!isAvailable)
        .accessibilityLabel(isPlaying ? "Pause" : "Play")
        .accessibilityValue(isBuffering ? Text(verbatim: "Загружается") : Text(verbatim: ""))
    }

    private var swipeSkipGesture: some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { value in
                guard !isAnimatingSwipe else { return }
                let h = value.translation.width
                guard abs(h) > abs(value.translation.height) else { return }
                withAnimation(.interactiveSpring()) {
                    dragOffset = h
                }
            }
            .onEnded { value in
                guard !isAnimatingSwipe else { return }
                let h = value.translation.width
                let velocity = value.velocity.width
                guard abs(h) > abs(value.translation.height) else {
                    bounceback()
                    return
                }

                let triggeredNext = h < -swipeThreshold || velocity < -velocityThreshold
                let triggeredPrev = h > swipeThreshold || velocity > velocityThreshold

                if triggeredNext || triggeredPrev {
                    commitSwipe(goNext: triggeredNext)
                } else {
                    bounceback()
                }
            }
    }

    private func coverId(of playerState: PlayerState) -> String {
        playerState.isLiveStream ? (playerState.currentRadio?.coverArt ?? "")
            : (playerState.currentTrack?.coverArtId ?? playerState.currentTrack?.id ?? "")
    }

    private func loadCover(_ id: String) async -> (id: String, image: PlatformImage?) {
        (id, id.isEmpty ? nil : await artworkCache?.load(coverArtId: id, tier: .thumb))
    }

    private func commitSwipe(goNext: Bool) {
        isAnimatingSwipe = true
        HapticFeedback.medium.trigger()

        let exitOffset = (goNext ? -1 : 1) * (barWidth + 16)
        // The track switches once the bar has left, and the bar comes back as soon as the player has
        // switched (before its stream starts); switching mid-slide cut the slide short.
        withAnimation(.easeIn(duration: 0.18)) {
            dragOffset = exitOffset
        } completion: {
            barIsAway = true
            awaitingTrack = true
            Task {
                let before = container?.playerState.currentIndex
                await skip(next: goNext)
                // Nothing to switch to (end of queue, error): the same title comes back the way it went.
                // The same song again (twice in a row in the queue) still counts as a switch.
                enterAfterSwipe(switched: container?.playerState.currentIndex != before)
            }
        }
    }

    private func skip(next: Bool) async {
        guard let player = container?.playerService else { return }
        do {
            // Swiping back always lands on the previous song; only the back button restarts after 3 s.
            if next { try await player.skipToNext() } else { try await player.skipToPreviousTrack() }
        } catch {
            toasts?.showError("Не удалось переключить песню")
        }
    }

    /// The new song comes in from the edge opposite to where the old one left; nothing switched, the same
    /// song comes back the way it went.
    private func enterAfterSwipe(switched: Bool) {
        guard awaitingTrack else { return }
        awaitingTrack = false
        Task {
            // The new cover goes in while the bar is away: put in mid-slide, it stood still while the bar moved.
            if switched, let playerState = container?.playerState {
                shownCover = await loadCover(coverId(of: playerState))
            }
            var instant = Transaction()
            instant.disablesAnimations = true
            if reduceMotion {
                withTransaction(instant) { dragOffset = 0 }
                barIsAway = false
                isAnimatingSwipe = false
                return
            }
            withTransaction(instant) { dragOffset = switched ? -dragOffset : dragOffset }
            // Next turn of the main loop: the jump to the far edge is drawn first, or the slide runs from the old side.
            DispatchQueue.main.async {
                withAnimation(.spring(duration: 0.38, bounce: 0)) {
                    dragOffset = 0
                } completion: {
                    barIsAway = false
                    isAnimatingSwipe = false
                }
            }
        }
    }

    private func bounceback() {
        withAnimation(.snappy(duration: 0.3)) {
            dragOffset = 0
        }
    }
}

/// How the bar's cover and text follow the song, whoever switched it: a skip, the song's end, the wave.
private struct TrackChange {
    let tag: String
    let transition: AnyTransition
    let animation: Animation?

    init(tag: String, barIsAway: Bool, reduceMotion: Bool) {
        self.tag = tag
        if barIsAway {
            // Swapped off screen at once: an animated swap kept the old song alive in the returning bar.
            animation = nil
            transition = .identity
            return
        }
        animation = reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.36, bounce: 0)
        if reduceMotion {
            transition = .opacity
        } else {
            // The old song is almost gone before the new one shows, so the two titles never read over each other.
            transition = .asymmetric(
                insertion: .offset(x: 24).combined(with: .opacity)
                    .animation(.spring(duration: 0.34, bounce: 0).delay(0.08)),
                removal: .offset(x: -24).combined(with: .opacity).animation(.easeOut(duration: 0.1)))
        }
    }

    /// The cover changes with its own id: the next song of the same album keeps it still.
    func cover(_ id: String) -> TrackChange {
        TrackChange(tag: id, transition: transition, animation: animation)
    }

    private init(tag: String, transition: AnyTransition, animation: Animation?) {
        self.tag = tag
        self.transition = transition
        self.animation = animation
    }
}

private extension View {
    /// Old and new song overlap in place while one leaves and the other arrives.
    func changing(with song: TrackChange) -> some View {
        ZStack(alignment: .leading) {
            self.id(song.tag).transition(song.transition)
        }
        .animation(song.animation, value: song.tag)
    }
}

/// VoiceOver reads the bar's text as one button that opens the player, not as loose title and artist.
private struct NowPlayingLabel: ViewModifier {
    let title: String
    let artist: String?

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "Сейчас играет: \(title)" + (artist.map { ", \($0)" } ?? "")))
            .accessibilityHint(Text(verbatim: "Открыть плеер"))
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("mini-player-title")
    }
}

// Reads tabViewBottomAccessoryPlacement from the environment and passes isInline
// down as a Bool so MiniPlayerAccessoryView doesn't need to declare the
// unavailable type at struct level.
@available(macOS 26.0, iOS 26.0, *)
private struct MiniPlayerPlacementReader<Content: View>: View {
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement: TabViewBottomAccessoryPlacement?
    @ViewBuilder let content: (Bool) -> Content

    var body: some View {
        content(placement == .inline)
    }
}
