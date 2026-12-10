import SwiftUI

// iPhone: нижний блок «Волны» (кнопка «Включить волну» и курс) в трёх видах на выбор.
// Вид задаёт аргумент запуска `-waveBlockVariant A|B|C`. После выбора лишние виды и переключатель удалить.

/// Где на iPhone живёт курс волны.
enum WaveBlockVariant: String {
    /// Плашка над таббаром видом мини-плеера: значок курса, подпись курса, стрелки.
    case a = "A"
    /// Стеклянная кнопка-меню «Курс» рядом с «Включить волну», во время игры в ряду инструментов.
    case b = "B"
    /// Системная панель сверху: карта курса, подпись курса, стрелки.
    case c = "C"

    static let current = UserDefaults.standard.string(forKey: "waveBlockVariant")
        .flatMap { WaveBlockVariant(rawValue: $0.uppercased()) } ?? .a
}

/// Подпись курса для кнопок: «Как обычно», «Энергичнее».
enum WaveCourseText {
    static func label(_ data: WaveScreenData) -> String {
        // Ошибку говорит экран волны, плашка её не повторяет.
        let raw = data.pendingCourse ?? data.state?.course.label ?? WaveModel.resetLabel
        return raw.prefix(1).uppercased() + raw.dropFirst()
    }

    /// Подпись — ещё не ответ сервера, а нажатая стрелка: пишется приглушённо.
    static func isPending(_ data: WaveScreenData) -> Bool {
        data.failure == nil && data.pendingCourse != nil
    }

    /// Ждём ответ сервера на поворот: стрелка, «Как обычно», карта или «Скажи словами».
    static func isWaiting(_ data: WaveScreenData) -> Bool {
        data.failure == nil && (data.pendingCourse != nil || data.isAsking || data.draft != nil)
    }

    /// «Дальше: Название · Исполнитель», пока волна играет; nil — волна не играет или дальше пусто.
    static func next(_ data: WaveScreenData) -> String? {
        guard data.failure == nil, data.isWave, data.isPlayingWave, let next = data.next else { return nil }
        let title = WaveText.splitTitle(next.title).main
        return next.artist.isEmpty ? "Дальше: \(title)" : "Дальше: \(title) · \(next.artist)"
    }

    /// Почему курс сейчас не повернуть (вместо серых стрелок); nil — можно.
    static func blocked(_ data: WaveScreenData) -> String? {
        if data.canSteer { return nil }
        // До включения сервер не ответил: загрузки не будет, пока он не ответит.
        let down = data.failure != nil || (data.isIdle && data.prepareFailed)
        return down ? "Повернуть получится, когда сервер ответит" : "Повернуть можно после загрузки"
    }

    /// Ширина строки системным шрифтом стиля `style` с учётом Dynamic Type.
    static func width(_ text: String, style: PlatformFont.TextStyle, weight: PlatformFont.Weight) -> CGFloat {
        #if os(macOS)
        let font = NSFont.systemFont(ofSize: NSFont.preferredFont(forTextStyle: style).pointSize, weight: weight)
        #else
        let font = UIFont.systemFont(ofSize: UIFont.preferredFont(forTextStyle: style).pointSize, weight: weight)
        #endif
        return ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }
}

#if os(macOS)
typealias PlatformFont = NSFont
#else
typealias PlatformFont = UIFont
#endif

// MARK: - Кнопка под шапкой

/// «Включить волну» под шапкой: системная кнопка, у варианта B рядом меню «Курс».
struct WavePhoneStartBlock: View {
    let title: String
    let data: WaveScreenData
    let actions: WaveActions
    let tint: Color

    @Environment(\.openWaveCourse) private var openCourse

    var body: some View {
        if WaveBlockVariant.current == .b, data.isWave {
            WaveGlassGroup {
                HStack(spacing: CassetteSpacing.m) {
                    WavePhoneStartButton(title: title, tint: tint, action: actions.start)
                    WaveCourseMenu(data: data, actions: actions, onOpen: openCourse) {
                        Label { Text(verbatim: "Курс") } icon: { Image(systemName: "dial.medium") }
                            .fontWeight(.semibold)
                            .lineLimit(1)
                    }
                    .fixedSize()
                    .modifier(WaveGlassButton())
                }
            }
        } else {
            WavePhoneStartButton(title: title, tint: tint, action: actions.start)
        }
    }
}

/// Стеклянная кнопка-капсула высотой с «Включить волну».
private struct WaveGlassButton: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            content
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .controlSize(.extraLarge)
        } else {
            content
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
        }
    }
}

// MARK: - A: плашка видом мини-плеера

/// Плашка «Курс» в слоте над таббаром, как мини-плеер: значок курса вместо обложки, подпись курса
/// и «Курс волны», справа стрелки без подложек. Подпись не режется: длинная идёт в две строки.
struct WaveCourseMiniPlayer: View {
    let data: WaveScreenData
    let actions: WaveActions
    /// Плашка сжата в строку таббара (iOS 26 при прокрутке): только карта и подпись.
    var isInline = false
    let onOpen: () -> Void

    private static let tile: CGFloat = 32
    private static let button: CGFloat = 44

    var body: some View {
        // Ширина плашки своя у каждой копии в хостах UIKit: решаем по ней на месте, ничего не записывая.
        GeometryReader { geo in
            let room = geo.size.width - CassetteSpacing.s - Self.tile - CassetteSpacing.m
                - (showsArrows ? 2 * Self.button + CassetteSpacing.xs : CassetteSpacing.m)
            row(room: room)
                .frame(width: geo.size.width, height: geo.size.height)
        }
        // Высоту аксессуара задаёт система: две строки крупнее xxLarge вылезают из плашки на кнопки плеера.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .environment(\.colorScheme, .dark)
    }

    private func row(room: CGFloat) -> some View {
        HStack(spacing: 0) {
            Button(action: onOpen) {
                HStack(spacing: CassetteSpacing.m) {
                    // Мини-карта в 32 pt читалась как штрихкод: на месте обложки значок, как у мини-плеера без обложки.
                    Image(systemName: "dial.medium")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(WaveColors.label)
                        .frame(width: Self.tile, height: Self.tile)
                        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
                    titles(room: room)
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "Курс: \(WaveCourseText.label(data).lowercased())"))
            .accessibilityValue(Text(verbatim: isInline ? "" : WaveCourseText.next(data) ?? ""))
            .accessibilityHint(Text(verbatim: "Открыть карту курса"))

            if showsArrows {
                nudge(.up, symbol: "arrow.up", label: "Энергичнее")
                nudge(.down, symbol: "arrow.down", label: "Спокойнее")
            }
        }
        .padding(.leading, CassetteSpacing.s)
        .padding(.trailing, CassetteSpacing.xs)
    }

    /// Стрелки только когда курс можно повернуть; пока волна грузится, вместо них строка «почему нет».
    private var showsArrows: Bool { !isInline && data.canSteer }

    /// Вторая строка: почему не повернуть, спиннер, пока ждём ответ на поворот, «Дальше: …», пока волна
    /// играет, иначе «Курс волны» (ошибку уже говорит подпись курса). Смена — наплывом.
    private var subtitle: some View {
        let text = subtitleText
        return ZStack(alignment: .leading) {
            if let text {
                Text(verbatim: text)
                    .font(.footnote)
                    .foregroundStyle(WaveColors.secondary)
                    .truncationMode(.tail)
            } else {
                WaveSpinner(size: 14)
            }
        }
        .id(text)
        .transition(.opacity)
    }

    /// Подпись курса и «Курс волны»; не влезает в строку — подпись в две строки без второй.
    @ViewBuilder
    private func titles(room: CGFloat) -> some View {
        let label = WaveCourseText.label(data)
        let fits = WaveCourseText.width(label, style: .subheadline, weight: .semibold) <= room
        let labelColor = WaveCourseText.isPending(data) ? WaveColors.secondary : WaveColors.label
        if fits || isInline {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: label)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(labelColor)
                    .minimumScaleFactor(0.85)
                if !isInline {
                    subtitle
                }
            }
            .lineLimit(1)
            .animation(.easeInOut(duration: 0.25), value: subtitleText)
        } else {
            Text(verbatim: label)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(labelColor)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
        }
    }

    /// Текст второй строки; nil — спиннер.
    private var subtitleText: String? {
        if data.failure != nil { return "Курс волны" }
        if let blocked = WaveCourseText.blocked(data) { return blocked }
        return WaveCourseText.isWaiting(data) ? nil : WaveCourseText.next(data) ?? "Курс волны"
    }

    /// Упёрлись в край карты: стрелка в эту сторону гаснет совсем, место за ней остаётся.
    private func nudge(_ dir: WaveNudge, symbol: String, label: String) -> some View {
        let enabled = data.canNudge(dir)
        return Button { actions.nudge(dir) } label: {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(WaveColors.label)
                .frame(width: Self.button, height: Self.button)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0)
        .animation(.easeOut(duration: 0.2), value: enabled)
        .accessibilityHidden(!enabled)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityHint(Text(verbatim: "Сдвинуть курс волны"))
    }
}

// MARK: - B: меню курса

/// Меню курса: подпись курса заголовком, «Энергичнее», «Спокойнее», «Как обычно» и карта.
struct WaveCourseMenu<MenuLabel: View>: View {
    let data: WaveScreenData
    let actions: WaveActions
    let onOpen: (() -> Void)?
    @ViewBuilder let label: () -> MenuLabel

    var body: some View {
        Menu {
            // Только доступные пункты; повернуть нельзя — строка «почему», а не серые пункты.
            Section {
                if let blocked = WaveCourseText.blocked(data) {
                    Text(verbatim: blocked)
                } else {
                    if data.canNudge(.up) { item("Энергичнее", symbol: "arrow.up") { actions.nudge(.up) } }
                    if data.canNudge(.down) { item("Спокойнее", symbol: "arrow.down") { actions.nudge(.down) } }
                    if data.state?.isDefault == false {
                        item("Как обычно", symbol: "arrow.uturn.backward", action: actions.reset)
                    }
                }
            } header: {
                // Второй строкой то, что заиграет следующим (как на плашке A).
                let next = WaveCourseText.isWaiting(data) ? nil : WaveCourseText.next(data)
                Text(verbatim: "Курс: \(WaveCourseText.label(data).lowercased())" + (next.map { "\n\($0)" } ?? ""))
            }
            if let onOpen {
                item("Карта курса", symbol: "map", action: onOpen)
            }
        } label: {
            label()
        }
        .menuOrder(.fixed)
        // Белым, как остальные кнопки комнаты, а не фиолетовым акцентом приложения.
        .tint(WaveColors.label)
        .accessibilityLabel(Text(verbatim: "Курс волны"))
        .accessibilityValue(Text(verbatim: WaveCourseText.label(data).lowercased()))
    }

    private func item(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label { Text(verbatim: title) } icon: { Image(systemName: symbol) }
        }
    }
}

// MARK: - C: курс в системной панели

#if os(iOS)
/// Курс в панели навигации над экраном: слева карта курса, посередине подпись курса (до двух строк,
/// не режется), справа стрелки. Стрелка видна, только когда в её сторону можно повернуть.
struct WaveCourseToolbar: ViewModifier {
    let onOpen: () -> Void

    @Environment(\.appContainer) private var container
    @Environment(ToastService.self) private var toasts

    func body(content: Content) -> some View {
        if let container {
            let wiring = WaveWiring(container: container, model: container.waveModel, toasts: toasts)
            let data = wiring.data, actions = wiring.actions
            content
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(action: onOpen) { Image(systemName: "map") }
                            .tint(WaveColors.label)
                            .accessibilityLabel(Text(verbatim: "Карта курса"))
                    }
                    ToolbarItem(placement: .principal) {
                        title(data)
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        if data.canNudge(.up) {
                            Button { actions.nudge(.up) } label: { Image(systemName: "arrow.up") }
                                .tint(WaveColors.label)
                                .accessibilityLabel(Text(verbatim: "Энергичнее"))
                        }
                        if data.canNudge(.down) {
                            Button { actions.nudge(.down) } label: { Image(systemName: "arrow.down") }
                                .tint(WaveColors.label)
                                .accessibilityLabel(Text(verbatim: "Спокойнее"))
                        }
                    }
                }
                .toolbarColorScheme(.dark, for: .navigationBar)
                .navigationBarTitleDisplayMode(.inline)
        } else {
            content
        }
    }

    /// Подпись курса; пока волна грузится, под ней почему стрелок нет (ошибку говорит сама подпись).
    private func title(_ data: WaveScreenData) -> some View {
        let label = WaveCourseText.label(data)
        let blocked = data.failure == nil ? WaveCourseText.blocked(data) : nil
        let waiting = blocked == nil && WaveCourseText.isWaiting(data)
        // Под подписью: почему не повернуть, спиннер, пока ждём ответ, или что заиграет следующим.
        let note = blocked ?? (waiting ? nil : WaveCourseText.next(data))
        return VStack(spacing: 0) {
            Text(verbatim: label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(WaveCourseText.isPending(data) ? WaveColors.secondary : WaveColors.label)
                .lineLimit(note == nil && !waiting ? 2 : 1)
                .minimumScaleFactor(0.8)
            ZStack {
                if let note {
                    Text(verbatim: note)
                        .font(.caption)
                        .foregroundStyle(WaveColors.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                } else if waiting {
                    WaveSpinner(size: 12)
                }
            }
            .id(note ?? (waiting ? "" : nil))
            .transition(.opacity)
        }
        .multilineTextAlignment(.center)
        .animation(.easeInOut(duration: 0.25), value: note ?? (waiting ? "" : nil))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Курс: \(label.lowercased())" + (note.map { ". \($0)" } ?? "")))
    }
}
#endif
