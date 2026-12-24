import SwiftUI

#if os(macOS)
/// Mac, раздел «Волна»: подборка и поверх неё полный экран волны. Подборка остаётся на месте,
/// «Назад» возвращает к той же прокрутке.
struct WaveHome: View {
    let isShowingWave: Bool
    /// Esc свободен: не занят поиском и полным плеером.
    let takesEscape: Bool
    let onBack: () -> Void

    @Environment(\.appContainer) private var container

    var body: some View {
        ZStack {
            WavePicksScreen()
                .disabled(isShowingWave)
                .accessibilityHidden(isShowingWave)
            if isShowingWave {
                WaveScreen()
                    .environment(\.waveEscape, takesEscape ? onBack : nil)
                    .transition(.opacity)
            }
        }
        .navigationTitle(Text(verbatim: "Волна"))
        .navigationSubtitle(Text(verbatim: isShowingWave ? course : ""))
        .toolbar {
            if isShowingWave {
                ToolbarItem(placement: .navigation) {
                    Button(action: onBack) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 14, weight: .semibold))
                            .cassetteGlassButton(size: 28)
                    }
                    .buttonStyle(.borderless)
                    .keyboardShortcut("[", modifiers: .command)
                    .help(Text(verbatim: "Назад (⌘[)"))
                    .accessibilityLabel(Text(verbatim: "Назад"))
                }
                .cassetteSharedBackgroundVisibility(.hidden)
            }
        }
    }

    /// Ошибку говорит строка под картой, подзаголовок окна её не повторяет.
    private var course: String {
        guard let label = (container?.waveModel.state?.course.label).map(WavePicksText.course) else { return "" }
        return label.prefix(1).uppercased() + label.dropFirst()
    }
}
#else
/// Полный плеер iPad: волна — её экран, узкое окно — колонка iPhone, остальное — прежний плеер.
struct PadPlayerView: View {
    @Environment(\.appContainer) private var container
    @Environment(\.dismiss) private var dismiss
    /// nil до первого замера.
    @State private var width: CGFloat?

    /// Уже две колонки экрана волны не помещаются.
    private static let wideMinWidth: CGFloat = 720

    var body: some View {
        if WaveCapsuleTarget(container) == .wave {
            Group {
                if let width, width < Self.wideMinWidth {
                    PhonePlayerView()
                } else if width != nil {
                    wave
                } else {
                    WaveRoomBackground(palette: .neutral)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        } else {
            FullPlayerView()
        }
    }

    private var wave: some View {
        WaveScreen()
            // Плеер поверх корня: свои тосты («Вернуть» после «Не нравится») здесь, сверху — внизу ползунки.
            .preference(key: ToastAtTopKey.self, value: true)
            .toastOverlay()
            .safeAreaInset(edge: .top, spacing: 0) { grabber }
            .environment(\.colorScheme, .dark)
    }

    /// Тап сворачивает плеер, как и свайп вниз.
    private var grabber: some View {
        Button { dismiss() } label: {
            Capsule()
                .fill(WaveColors.tertiary)
                .frame(width: 36, height: 5)
                .frame(maxWidth: .infinity, minHeight: CassetteHitTarget.minimum)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "Свернуть плеер"))
    }
}
#endif
