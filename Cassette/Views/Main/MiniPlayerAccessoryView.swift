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
    @State private var dragOffset: CGFloat = 0
    @State private var isAnimatingSwipe = false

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
        let coverArtId = isLiveStream ? (playerState.currentRadio?.coverArt ?? "") : (playerState.currentTrack?.coverArtId ?? playerState.currentTrack?.id ?? "")
        let title = isLiveStream ? (playerState.currentRadio?.name ?? "") : (playerState.currentTrack?.title ?? "")
        let artist: String? = isLiveStream ? String(localized: "Live Radio") : playerState.currentTrack?.artist
        let audioFormat: String? = isLiveStream ? nil : playerState.currentTrack?.audioFormat
        let isPlaying = playerState.playbackState == .playing
        let isAvailable = playerState.isPlaybackAvailable

        Group {
            if isInline {
                inlineBar(coverArtId: coverArtId, title: title, artist: artist, audioFormat: audioFormat, isPlaying: isPlaying, isAvailable: isAvailable, isLiveStream: isLiveStream)
                    .transition(.opacity)
            } else {
                expandedBar(playerState: playerState, coverArtId: coverArtId, title: title, artist: artist, audioFormat: audioFormat, isPlaying: isPlaying, isAvailable: isAvailable, isLiveStream: isLiveStream)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: isInline)
        .offset(x: dragOffset)
        .opacity(1.0 - min(Double(abs(dragOffset)) / 200.0, 0.4))
        .contentShape(Rectangle())
        .onTapGesture { showingFullPlayer = true }
        .gesture(isAvailable && !isLiveStream ? swipeSkipGesture : nil)
    }

    private func inlineBar(coverArtId: String, title: String, artist: String?, audioFormat: String?, isPlaying: Bool, isAvailable: Bool, isLiveStream: Bool) -> some View {
        HStack(spacing: CassetteSpacing.m) {
            CoverArtCard(id: coverArtId, size: 36)
                .opacity(isAvailable ? 1.0 : 0.5)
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
            Spacer(minLength: 0)
            // Зона 44 выходит за строку, не раздвигая её.
            playPauseButton(isPlaying: isPlaying, isAvailable: isAvailable)
                .frame(height: 36)
        }
        .padding(.horizontal, CassetteSpacing.m)
        .padding(.vertical, CassetteSpacing.s)
    }

    private func expandedBar(playerState: PlayerState, coverArtId: String, title: String, artist: String?, audioFormat: String?, isPlaying: Bool, isAvailable: Bool, isLiveStream: Bool) -> some View {
        // While the full player covers the mini bar, skip reading position — that read is what drives the
        // capsule's per-tick (500ms) re-render, and the capsule is off-screen so its value can't be seen.
        // The `||` short-circuits before touching playerState.position when showingFullPlayer is true.
        let progress = showingFullPlayer || playerState.duration <= 0
            ? 0.0
            : playerState.position / playerState.duration
        return VStack(spacing: 0) {
            HStack(alignment: .center, spacing: CassetteSpacing.m) {
                CoverArtCard(id: coverArtId, size: 36)
                    .opacity(isAvailable ? 1.0 : 0.5)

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

                Spacer(minLength: 0)

                // Зоны нажатия 44 вплотную: центры значков на прежнем расстоянии, промах между ними
                // попадает в кнопку, а не открывает плеер. Строка остаётся в 36, зона выходит за неё.
                HStack(spacing: 0) {
                    playPauseButton(isPlaying: isPlaying, isAvailable: isAvailable)
                    if isAvailable && !isLiveStream {
                        Button {
                            HapticFeedback.light.trigger()
                            Task { try? await container?.playerService.skipToNext() }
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
                .contentTransition(.symbolEffect(.replace))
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

    private func commitSwipe(goNext: Bool) {
        isAnimatingSwipe = true
        HapticFeedback.medium.trigger()

        let exitOffset: CGFloat = goNext ? -300 : 300
        withAnimation(.easeIn(duration: 0.18)) {
            dragOffset = exitOffset
        }

        Task {
            if goNext {
                try? await container?.playerService.skipToNext()
            } else {
                try? await container?.playerService.skipToPrevious()
            }

            let entryOffset: CGFloat = goNext ? 300 : -300
            await MainActor.run {
                dragOffset = entryOffset
                withAnimation(.snappy(duration: 0.35)) {
                    dragOffset = 0
                }
                isAnimatingSwipe = false
            }
        }
    }

    private func bounceback() {
        withAnimation(.snappy(duration: 0.3)) {
            dragOffset = 0
        }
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
