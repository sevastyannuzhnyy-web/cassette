// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI
import SwiftSonic

/// iPhone, вкладка «Волна», пока играет не волна: что звучит, пауза и «Дальше», как у мини-плеера
/// (мини-плеера на этой вкладке нет). Тап по строке открывает полный плеер. У радио только пауза.
struct WavePlayingElsewhereRow: View {
    let player: PlayerState
    /// Под ошибкой с кнопками места нет: на крупном шрифте всё равно одна строка, иначе низ уезжает под плашку «Курс».
    var singleLine = false

    @Environment(\.appContainer) private var container
    @Environment(\.openFullPlayer) private var fullPlayer
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(ToastService.self) private var toasts: ToastService?

    var body: some View {
        let isLive = player.isLiveStream
        let title = isLive ? (player.currentRadio?.name ?? "") : (player.currentTrack?.title ?? "")
        let artist = isLive ? String(localized: "Live Radio") : (player.currentTrack?.artist ?? "")
        let coverId = isLive
            ? (player.currentRadio?.coverArt ?? "")
            : (player.currentTrack?.coverArtId ?? player.currentTrack?.id ?? "")
        let isAvailable = player.isPlaybackAvailable
        HStack(spacing: CassetteSpacing.xs) {
            Button { fullPlayer?.open() } label: {
                HStack(spacing: CassetteSpacing.m) {
                    CoverArtCard(id: coverId, size: WaveMetrics.accessoryCover)
                        .opacity(isAvailable ? 1 : 0.5)
                    VStack(alignment: .leading, spacing: CassetteSpacing.xs) {
                        Text(verbatim: title)
                            .font(.cassetteCellTitle)
                            .foregroundStyle(WaveColors.label)
                        if isAvailable {
                            Text(verbatim: artist)
                                .font(.cassetteCaption)
                                .foregroundStyle(WaveColors.secondary)
                        } else {
                            Text("Reconnect to resume")
                                .font(.cassetteCaption)
                                .foregroundStyle(WaveColors.secondary)
                        }
                    }
                    // Крупный шрифт: название и исполнитель в две строки, значки кнопок растут не дальше
                    // xxxLarge (`glyphCap`), чтобы тексту осталась ширина.
                    .lineLimit(dynamicTypeSize.isAccessibilitySize && !singleLine ? 2 : 1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "Сейчас играет: \(title), \(artist)"))
            .accessibilityHint(Text(verbatim: "Открыть плеер"))
            playPause(isAvailable: isAvailable)
            if isAvailable && !isLive {
                Button {
                    HapticFeedback.light.trigger()
                    Task {
                        do { try await container?.playerService.skipToNext() } catch { toasts?.showError("Не удалось переключить песню") }
                    }
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.title3)
                        .dynamicTypeSize(Self.glyphCap)
                        .foregroundStyle(WaveColors.label)
                        .cassetteHitTarget()
                }
                .buttonStyle(WaveRoundButtonStyle())
                .accessibilityLabel("Skip to next")
            }
        }
        .padding(.leading, CassetteSpacing.m)
        .padding(.trailing, CassetteSpacing.xs)
        .padding(.vertical, CassetteSpacing.xs)
        .waveGlassCapsule()
        .cassetteMatchedTransitionSource(id: fullPlayer?.zoomID, in: fullPlayer?.zoom)
    }

    private static let glyphCap: PartialRangeThrough<DynamicTypeSize> = ...DynamicTypeSize.xxxLarge

    /// Как у мини-плеера: пока звука нет, крутилка на месте значка, нажатие всё равно ставит паузу.
    private func playPause(isAvailable: Bool) -> some View {
        let isPlaying = player.playbackState == .playing
        let isBuffering = player.isBuffering
        return Button {
            HapticFeedback.medium.trigger()
            Task {
                await PlaybackCommandOrigin.$current.withValue(.ui) {
                    if isPlaying {
                        await container?.playerService.pause()
                    } else {
                        await container?.playerService.resume()
                    }
                }
            }
        } label: {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.title3)
                .dynamicTypeSize(Self.glyphCap)
                .foregroundStyle(WaveColors.label)
                .opacity(isBuffering ? 0 : isAvailable ? 1 : 0.3)
                .overlay { if isBuffering { ProgressView().tint(WaveColors.label) } }
                .cassetteHitTarget()
        }
        .buttonStyle(WaveRoundButtonStyle())
        .disabled(!isAvailable)
        .accessibilityLabel(isPlaying ? "Pause" : "Play")
        .accessibilityValue(isBuffering ? Text(verbatim: "Загружается") : Text(verbatim: ""))
    }
}
