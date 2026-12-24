import SwiftUI

/// Управление под текстом песни на его листе: пауза, перемотка, следующая песня. Стоит во всех состояниях текста.
/// Где текст встроен в плеер, кнопки уже рядом, и полосы нет.
struct LyricsTransportBar: View {
    /// От низа экрана: где строки текста начинают таять и где их уже не видно.
    static let fadeStart: CGFloat = 120
    static let fadeEnd: CGFloat = 66
    /// Сколько места снизу занимает полоса.
    static let clearance = height + bottomGap

    private static let height: CGFloat = 56
    private static let bottomGap: CGFloat = 14
    private static let background = Color(red: 58 / 255, green: 58 / 255, blue: 62 / 255).opacity(0.94)

    let player: PlayerState
    let togglePlay: () -> Void
    let skip: () -> Void
    /// Возвращается, когда плеер уже на новом месте.
    let seek: (TimeInterval) async -> Void

    private var isEnabled: Bool { player.hasNowPlaying && player.isPlaybackAvailable }

    var body: some View {
        HStack(spacing: 6) {
            playButton
            if player.isLiveStream {
                Text("Live Radio")
                    .font(.cassetteCellTitle)
                    .foregroundStyle(WaveColors.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            } else {
                LyricsScrubRow(player: player, isEnabled: isEnabled, seek: seek)
                skipButton
            }
        }
        .padding(.horizontal, 6)
        .frame(height: Self.height)
        .background(Self.background, in: Capsule())
        // Высота полосы постоянная: крупнее время вытесняет ползунок.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(.horizontal, CassetteSpacing.m)
        .padding(.bottom, Self.bottomGap)
        .accessibilityElement(children: .contain)
    }

    private var playButton: some View {
        let isPlaying = player.playbackState == .playing
        let isLoading = player.playbackState == .loading
        // Ждём звук: тот же индикатор, но тап ставит на паузу, как в большом плеере.
        let isWaiting = isLoading || player.isBuffering
        return Button(action: togglePlay) {
            glyph(isPlaying ? "pause.fill" : "play.fill")
                .opacity(isWaiting ? 0 : 1)
                .overlay { if isWaiting { ProgressView().tint(WaveColors.label) } }
        }
        .buttonStyle(WaveRoundButtonStyle())
        .disabled(!isEnabled || isLoading)
        .opacity(isEnabled ? 1 : 0.35)
        .accessibilityLabel(Text(verbatim: isPlaying ? "Пауза" : "Слушать"))
        .accessibilityValue(Text(verbatim: isWaiting ? "Загружается" : ""))
    }

    private var skipButton: some View {
        Button(action: skip) { glyph("forward.fill") }
            .buttonStyle(WaveRoundButtonStyle())
            .disabled(!isEnabled)
            .opacity(isEnabled ? 1 : 0.35)
            .accessibilityLabel(Text(verbatim: "Следующая"))
    }

    private func glyph(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(WaveColors.label)
            .frame(width: CassetteHitTarget.minimum, height: CassetteHitTarget.minimum)
            .contentShape(Circle())
    }
}

/// Время и ползунок. Позицию читает здесь: раз в полсекунды перерисовывается только эта строка.
private struct LyricsScrubRow: View {
    let player: PlayerState
    let isEnabled: Bool
    let seek: (TimeInterval) async -> Void

    @State private var scrubber = LyricsScrubber()

    private static let timeFont = Font.system(.caption, design: .monospaced, weight: .medium)

    var body: some View {
        let songId = player.currentTrack?.id
        let duration = player.duration > 0 ? player.duration : (player.currentTrack?.duration ?? 0)
        let total = max(1, duration)
        let position = scrubber.position(in: player)
        HStack(spacing: 6) {
            // Место под самое длинное время: на 10:00 ползунок не сжимается под пальцем.
            time(duration)
                .hidden()
                .overlay { time(position) }
                .accessibilityHidden(true)
            ProgressSlider(
                value: Binding(get: { position }, set: { scrubber.move(to: $0) }),
                total: total,
                onEditingChanged: { editing in
                    if editing { scrubber.begin(in: player) } else { release() }
                },
                trackColor: Color.white.opacity(0.16),
                fillColor: CassetteColors.accent,
                height: CassetteHitTarget.minimum,
                trackHeight: WaveMetrics.progressHeight
            )
            // Песня сменилась под пальцем: ползунок отпускает его.
            .id(songId)
            .disabled(!isEnabled)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "Перемотка"))
            .accessibilityValue(Text(verbatim: LyricsScrubber.spoken(position)))
            .accessibilityAdjustableAction { direction in
                guard isEnabled else { return }
                switch direction {
                case .increment: scrubber.step(forward: true, total: total, in: player)
                case .decrement: scrubber.step(forward: false, total: total, in: player)
                @unknown default: return
                }
                release()
            }
            time(duration)
                .accessibilityLabel(Text(verbatim: "Длительность \(LyricsScrubber.spoken(duration))"))
        }
        // Ждём звук: прогресс стоит, поэтому тускнеет, как в большом плеере.
        .opacity(player.isBuffering || !isEnabled ? 0.4 : 1)
        .animation(.easeInOut(duration: 0.2), value: player.isBuffering)
        .onChange(of: songId) { scrubber.cancel() }
    }

    private func release() {
        Task { await scrubber.release(in: player, seek: seek) }
    }

    private func time(_ t: TimeInterval) -> some View {
        Text(verbatim: WaveProgressRow.format(t))
            .font(Self.timeFont)
            .foregroundStyle(WaveColors.secondary)
            .lineLimit(1)
            .fixedSize()
            .frame(minWidth: 32)
    }
}

/// Перемотка под пальцем: показывает выбранное место, пока его держат и пока плеер туда не встал.
@Observable
@MainActor
final class LyricsScrubber {
    private struct Scrub {
        let songId: String?
        var position: TimeInterval
    }

    private var scrub: Scrub?
    /// Растёт с каждым касанием и отпусканием: закончившийся seek не сбрасывает то, что тянут уже после него.
    @ObservationIgnored private var turn = 0

    func position(in player: PlayerState) -> TimeInterval {
        guard let scrub, scrub.songId == player.currentTrack?.id else { return player.position }
        return scrub.position
    }

    func begin(in player: PlayerState) {
        turn += 1
        scrub = Scrub(songId: player.currentTrack?.id, position: player.position)
    }

    func move(to position: TimeInterval) {
        scrub?.position = position
    }

    /// Шаг VoiceOver: двадцатая часть песни, как у ползунка большого плеера.
    func step(forward: Bool, total: TimeInterval, in player: PlayerState) {
        let target = position(in: player) + total * (forward ? 0.05 : -0.05)
        scrub = Scrub(songId: player.currentTrack?.id, position: min(max(target, 0), total))
    }

    /// Место выбирали в другой песне: перемотки нет.
    func release(in player: PlayerState, seek: (TimeInterval) async -> Void) async {
        turn += 1
        let mine = turn
        guard let target = scrub, target.songId == player.currentTrack?.id else {
            scrub = nil
            return
        }
        await seek(target.position)
        if turn == mine { scrub = nil }
    }

    func cancel() {
        turn += 1
        scrub = nil
    }

    /// Время словами для VoiceOver: «1 минута 28 секунд».
    static func spoken(_ t: TimeInterval) -> String {
        Duration.seconds(max(0, Int(t))).formatted(
            .units(allowed: [.hours, .minutes, .seconds], width: .wide).locale(Locale(identifier: "ru_RU"))
        )
    }
}
