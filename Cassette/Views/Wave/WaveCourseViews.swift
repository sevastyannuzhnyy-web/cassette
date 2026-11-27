import SwiftUI

// iPhone: плашка «Курс» над таббаром на вкладке «Волна» и лист «Курс волны» с картой.

/// Плашка «Курс»: мини-карта с точкой, подпись курса, ↑ и ↓. Тап открывает лист с картой.
struct WaveCourseAccessory: View {
    let data: WaveScreenData
    let actions: WaveActions
    /// Плашка сжата в строку таббара (iOS 26 при прокрутке): только мини-карта и подпись.
    var isInline = false
    let onOpen: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onOpen) {
                HStack(spacing: 11) {
                    WaveMiniMap(data: data)
                        .frame(width: WaveMetrics.accessoryButton, height: WaveMetrics.accessoryButton)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: "Курс")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(WaveColors.secondary)
                        Text(verbatim: label)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(WaveColors.label)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, CassetteSpacing.xs)
                .frame(height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "Курс: \(label)"))
            .accessibilityHint(Text(verbatim: "Открыть карту волны"))

            if !isInline {
                nudgeButton(.up, symbol: "arrow.up", label: "Энергичнее")
                nudgeButton(.down, symbol: "arrow.down", label: "Спокойнее")
            }
        }
        .padding(.horizontal, 6)
        .environment(\.colorScheme, .dark)
    }

    private var label: String {
        if data.failure != nil { return "сервер не отвечает" }
        return data.state?.course.label ?? "как обычно"
    }

    private func nudgeButton(_ dir: WaveNudge, symbol: String, label: String) -> some View {
        let enabled = data.canNudge(dir)
        return Button { actions.nudge(dir) } label: {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(WaveColors.label)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.white.opacity(0.1)))
                .contentShape(Circle())
        }
        .buttonStyle(WavePressStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(Text(verbatim: label))
    }
}

/// Карта в 40 pt: точки альбомов и кольцо курса.
struct WaveMiniMap: View {
    let data: WaveScreenData

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let geometry = WaveMapGeometry(size: geo.size, insets: WaveMapInsets(top: 5, leading: 5, bottom: 5, trailing: 5),
                                           bounds: data.map?.bounds)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    for album in data.map?.albums ?? [] {
                        let p = geometry.point(x: album.x, y: album.y)
                        ctx.fill(Path(CGRect(x: p.x - 0.75, y: p.y - 0.75, width: 1.5, height: 1.5)),
                                 with: .color(Color.white.opacity(0.32)))
                    }
                }
                if let c = data.shownCourse {
                    Circle()
                        .strokeBorder(WaveColors.label, lineWidth: 2)
                        .frame(width: 11, height: 11)
                        .position(geometry.point(c))
                        .animation(WaveMotion.pick(WaveMotion.move, reduceMotion: reduceMotion), value: c)
                }
            }
        }
        .background(Color.black.opacity(0.3))
        .clipShape(RoundedRectangle(cornerRadius: 11))
        .accessibilityHidden(true)
    }
}

/// Лист «Курс волны»: карта, «почему» или ответ Claude, поле словами, «Дальше».
struct WaveCourseSheet: View {
    let data: WaveScreenData
    let actions: WaveActions
    let palette: WaveRoomPalette

    @Environment(\.dismiss) private var dismiss
    @State private var askText = ""
    @FocusState private var askFocused: Bool
    @State private var hoverRef: String?
    @State private var isDragging = false

    var body: some View {
        let suggesting = askFocused && askText.isEmpty && data.canSteer && !data.isAsking
        var say = WaveSay.make(data, isDragging: isDragging, suggesting: suggesting)
        say.showsReset = false
        return VStack(spacing: 0) {
            header
            WaveMapView(data: data, actions: actions, metrics: .phone, accent: palette.accent,
                        highlightTrackId: hoverRef, isDragging: $isDragging)
                .aspectRatio(1, contentMode: .fit)
            WaveSayView(say: say, actions: actions, lineHeight: 20, maxLines: 3,
                        onSuggestion: { s in askText = s; actions.send(s, clearing: $askText) { askFocused = false } })
                .frame(height: 84, alignment: .top)
                .padding(.top, 14)
            WaveAskField(text: $askText, focused: $askFocused, isAsking: data.isAsking,
                         enabled: data.canSteer, height: 46, onSubmit: { actions.send($0, clearing: $askText) { askFocused = false } })
                .padding(.top, 6)
            if !askFocused, !data.upNext.isEmpty {
                next
                    .padding(.top, 18)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .background {
            LinearGradient(colors: [palette.surface, palette.bottom], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
        .environment(\.colorScheme, .dark)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onChange(of: data.state?.isDefault) { _, isDefault in
            if isDefault == true, !data.isAsking { askText = "" }
        }
    }

    private var header: some View {
        HStack {
            Button(action: actions.reset) {
                Text(verbatim: "Как обычно")
                    .font(.system(size: 17))
                    .foregroundStyle(isDefault ? WaveColors.tertiary : WaveColors.label)
            }
            .buttonStyle(.plain)
            .disabled(isDefault || !data.canSteer)
            .frame(width: 110, alignment: .leading)
            Spacer()
            Text(verbatim: "Курс волны")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(WaveColors.label)
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(WaveColors.label)
                    .frame(width: 36, height: 36)
                    .waveGlassCircle()
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "Закрыть"))
            .frame(width: 110, alignment: .trailing)
        }
        .frame(height: 50)
        .padding(.top, 6)
    }

    private var isDefault: Bool { data.state?.isDefault ?? true }

    private var next: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "Дальше")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(WaveColors.secondary)
                .padding(.bottom, CassetteSpacing.xs)
            ForEach(data.upNext.prefix(3), id: \.id) { track in
                HStack(spacing: CassetteSpacing.m) {
                    WaveCover(id: track.coverId, size: 42, cornerRadius: 7)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: track.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(WaveColors.label)
                        Text(verbatim: track.artist)
                            .font(.system(size: 13))
                            .foregroundStyle(WaveColors.secondary)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(height: 54)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Подключение к WaveModel (MainTabView)

/// Плашка «Курс», подключённая к WaveModel.
struct WaveCourseAccessoryHost: View {
    let onOpen: () -> Void

    @Environment(\.appContainer) private var container
    @Environment(ToastService.self) private var toasts

    var body: some View {
        if let container {
            let wiring = WaveWiring(container: container, model: container.waveModel, toasts: toasts)
            #if os(iOS)
            if #available(iOS 26.0, *) {
                WaveAccessoryPlacementReader { inline in
                    WaveCourseAccessory(data: wiring.data, actions: wiring.actions, isInline: inline, onOpen: onOpen)
                }
            } else {
                WaveCourseAccessory(data: wiring.data, actions: wiring.actions, onOpen: onOpen)
            }
            #else
            WaveCourseAccessory(data: wiring.data, actions: wiring.actions, onOpen: onOpen)
            #endif
        }
    }
}

/// Лист «Курс волны», подключённый к WaveModel. Комната листа из уже извлечённого цвета обложки.
struct WaveCourseSheetHost: View {
    @Environment(\.appContainer) private var container
    @Environment(ToastService.self) private var toasts
    @Environment(DominantColorExtractor.self) private var colorExtractor

    var body: some View {
        if let container {
            let wiring = WaveWiring(container: container, model: container.waveModel, toasts: toasts)
            let data = wiring.data
            let palette = data.current.flatMap { colorExtractor.cachedColor(for: $0.coverId) }
                .map { WaveRoomPalette(color: $0) } ?? .neutral
            WaveCourseSheet(data: data, actions: wiring.actions, palette: palette)
        }
    }
}

#if os(iOS)
/// Читает, свёрнута ли плашка в строку таббара (как MiniPlayerPlacementReader).
@available(iOS 26.0, *)
private struct WaveAccessoryPlacementReader<Content: View>: View {
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement: TabViewBottomAccessoryPlacement?
    @ViewBuilder let content: (Bool) -> Content

    var body: some View {
        content(placement == .inline)
    }
}
#endif
