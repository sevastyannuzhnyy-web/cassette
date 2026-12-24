import SwiftUI

// Под картой: одна строка объяснения («Почему этот трек», курс, ответ Claude, ошибка),
// «Дальше: …» и поле «Скажи словами».

/// Что сейчас говорит волна под картой.
struct WaveSay {
    enum Mark { case none, failure, spinner }

    var label: String
    var mark: Mark = .none
    var words: [[WaveText.Piece]] = []
    /// Меняется вместе с текстом: новый текст входит заново.
    var key: String = ""
    var animateWords = false
    var showsReset = false
    /// Подпись курса у «Как обычно»: отдельно от заголовка текста, чтобы «почему» не выглядело описанием курса.
    var course: String?
    var showsRetry = false
    /// Рядом с «Повторить»: волна молчит, Navidrome отвечает.
    var showsShuffle = false
    var suggestions: [String] = []
    /// Подсказки свои («Недавно»): у чипа значок вставки.
    var suggestsRecent = false
    /// Курс не трогали: одна тихая строка «Начну с …» без подписи сверху.
    var quiet = false

    static let examples = ["что-то злое для зала", "спокойнее, под учёбу", "в духе Pete Rock, но новое"]

    /// iPhone: под шапкой только ошибка и подгрузка. «Почему этот трек» по пункту меню «…», места не занимает.
    static func phoneStatus(_ data: WaveScreenData) -> WaveSay? {
        let say = make(data, isDragging: false, suggesting: false, maxLength: 90)
        return say.mark == .none ? nil : say
    }

    static func make(_ data: WaveScreenData, isDragging: Bool, suggesting: Bool, maxLength: Int? = nil) -> WaveSay {
        if let failure = data.failure {
            // Что случилось, говорит текст; подпись его не повторяет.
            return WaveSay(label: "Связь", mark: .failure, words: WaveText.words(failure), key: "failed:\(failure)",
                           showsRetry: true, showsShuffle: data.canShuffleLibrary)
        }
        if data.isLoading {
            return WaveSay(label: "Включаю волну", mark: .spinner, key: "loading")
        }
        if isDragging, let draft = data.draft {
            let near = WaveMapLayout.nearestAlbums(to: draft, in: data.map?.albums ?? [], count: 2)
            var text = ""
            var refs: [(range: Range<String.Index>, id: String)] = []
            for (i, a) in near.enumerated() {
                if i > 0 { text += " и " }
                let start = text.endIndex
                text += "\(a.artist) «\(a.album)»"
                refs.append((start..<text.endIndex, a.albumId))
            }
            return WaveSay(label: near.isEmpty ? "Курс" : "Рядом", words: WaveText.words(text, refs: refs), key: "drag")
        }
        if data.isAsking {
            return WaveSay(label: "Claude", mark: .spinner, words: WaveText.words("Думаю…"), key: "asking")
        }
        if suggesting {
            return data.recentAsks.isEmpty
                ? WaveSay(label: "Например", key: "suggest", suggestions: examples)
                : WaveSay(label: "Недавно", key: "suggest", suggestions: data.recentAsks, suggestsRecent: true)
        }
        let showsReset = data.state.map { !$0.isDefault } ?? false
        let course = showsReset ? data.state?.course.label : nil
        if let answer = data.state?.answer, !answer.isEmpty {
            let tracks = (data.state?.answerTrackIds ?? []).compactMap { data.track($0) }
            let refs = WaveText.refs(in: answer, tracks: tracks)
            return WaveSay(label: "Claude", words: WaveText.words(answer, refs: refs), key: "answer:\(answer)",
                           animateWords: true, showsReset: showsReset, course: course)
        }
        if data.isIdle {
            if let first = data.queue.first {
                let text = startLine(first)
                let refs = [(range: text.startIndex..<text.endIndex, id: first.id)]
                return WaveSay(label: "", words: WaveText.words(text, refs: refs), key: "idle:\(first.id)", quiet: true)
            }
            return WaveSay(label: "", words: WaveText.words("Подберу под курс"), key: "idle", quiet: true)
        }
        guard let current = data.current else {
            return WaveSay(label: "Волна", words: WaveText.words("Очередь пуста."), key: "empty")
        }
        let why = maxLength.map { WaveText.trimToSentence(current.why, maxLength: $0) } ?? current.why
        return WaveSay(label: "Почему эта песня", words: WaveText.words(why), key: "why:\(current.id)",
                       showsReset: showsReset, course: course)
    }

    /// «Начну с «Название» · Артист»: курс не трогали, объяснять нечего.
    static func startLine(_ track: WaveTrack) -> String {
        let artist = track.artist.components(separatedBy: ", ").first ?? track.artist
        let title = "«\(WavePicksText.clean(track.title))»"
        return artist.isEmpty ? "Начну с \(title)" : "Начну с \(title) · \(artist)"
    }
}

/// Блок объяснения под картой (Mac) и в листе курса (iPhone).
struct WaveSayView: View {
    let say: WaveSay
    let actions: WaveActions
    var lineHeight: CGFloat
    /// Предел строк текста, дальше прокрутка внутри; nil — текст целиком, высота по содержимому.
    var maxLines: Int? = 3
    /// iPhone: подсказки одной строкой с прокруткой вбок, чтобы блок не рос и не наезжал на поле.
    var scrollsSuggestions = false
    /// iPhone: «Повторить» и «Перемешать медиатеку» под текстом, как на экране волны, а не в строке
    /// подписи: вдвоём рядом с подписью они в ширину листа не влезают.
    var actionsBelow = false
    var onHoverRef: (String?) -> Void = { _ in }
    var onSuggestion: (String) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Шаг строки растёт с крупным шрифтом вместе с cassetteWaveBody, иначе строки наезжают друг на друга.
    @ScaledMetric(relativeTo: .subheadline) private var lineScale: CGFloat = 1
    @ScaledMetric(relativeTo: .footnote) private var labelRowHeight: CGFloat = 16
    private var scaledLineHeight: CGFloat { lineHeight * lineScale }

    private var words: some View {
        ZStack(alignment: .topLeading) {
            WaveRichText(words: say.words, font: .cassetteWaveBody, lineHeight: scaledLineHeight,
                         animateWords: say.animateWords, onHoverRef: onHoverRef)
                .id(say.key)
                // В листе iPhone текст меняется на снятии фокуса, пока уезжает клавиатура: кроссфейд там виден
                // как два текста разом, поэтому смена сразу.
                .transition(scrollsSuggestions ? .identity
                            : .opacity.animation(reduceMotion ? WaveMotion.reduced : .easeOut(duration: 0.2)))
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    #if os(macOS)
    private static let quietFont = Font.cassetteWaveMeta
    #else
    private static let quietFont = Font.cassetteWaveBody
    #endif

    var body: some View {
        if say.quiet {
            quietLine
        } else {
            full
        }
    }

    /// 15 pt без жирного; на крупном шрифте переносится, а не режется.
    private var quietLine: some View {
        let text = say.words.map { $0.map(\.text).joined() }.joined(separator: " ")
        let ref = say.words.lazy.flatMap { $0 }.compactMap(\.ref).first
        return Text(verbatim: text)
            .font(Self.quietFont)
            .foregroundStyle(WaveColors.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onHover { inside in if let ref { onHoverRef(inside ? ref : nil) } }
            .id(say.key)
    }

    private var full: some View {
        VStack(alignment: .leading, spacing: CassetteSpacing.s) {
            HStack(spacing: CassetteSpacing.m) {
                HStack(spacing: 7) {
                    switch say.mark {
                    case .failure:
                        Circle().fill(WaveColors.failure).frame(width: 8, height: 8)
                    case .spinner:
                        WaveSpinner(size: 14)
                    case .none:
                        EmptyView()
                    }
                    Text(verbatim: say.label)
                        .font(.cassetteWaveLabel)
                        .foregroundStyle(WaveColors.secondary)
                        .lineLimit(1)
                }
                .fixedSize()
                Spacer(minLength: CassetteSpacing.s)
                if say.showsReset, let course = say.course, !course.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        Text(verbatim: "Курс · \(course)")
                        Text(verbatim: course)
                    }
                    .font(.cassetteWaveLabel)
                    .foregroundStyle(WaveColors.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                }
                if say.showsReset {
                    Button(action: actions.reset) {
                        Label { Text(verbatim: "Как обычно") } icon: { Image(systemName: "arrow.counterclockwise") }
                            .font(.cassetteWaveLabel)
                            .foregroundStyle(WaveColors.label)
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 10)
                            .frame(height: WaveMetrics.chipHeight)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(WaveCapsuleButtonStyle())
                    .help(Text(verbatim: "Вернуть курс «как обычно»"))
                }
                if say.showsShuffle, !actionsBelow {
                    Button(action: actions.shuffleLibrary) {
                        Text(verbatim: "Перемешать медиатеку")
                            .font(.cassetteWaveLabel)
                            .foregroundStyle(WaveColors.label)
                            .lineLimit(1)
                            .padding(.horizontal, WaveMetrics.chipPadding)
                            .frame(height: WaveMetrics.chipHeight)
                            .background(WaveColors.fill, in: Capsule())
                            .cassetteHitTarget()
                    }
                    .buttonStyle(WavePressStyle())
                }
                if say.showsRetry, !actionsBelow {
                    Button(action: actions.retry) {
                        Text(verbatim: "Повторить")
                            .font(.cassetteWaveLabel)
                            .foregroundStyle(WaveColors.onLabel)
                            .padding(.horizontal, WaveMetrics.chipPadding)
                            .frame(height: WaveMetrics.chipHeight)
                            .background(WaveColors.label, in: Capsule())
                            .cassetteHitTarget()
                    }
                    .buttonStyle(WavePressStyle())
                }
            }
            // Растёт со шрифтом: на крупном подпись «Например» в 16 pt наезжала на подсказки под ней.
            .frame(height: labelRowHeight)

            if !say.words.isEmpty {
                Group {
                    if let maxLines {
                        // Текст не режется: влез в `maxLines` строк — стоит как есть, длиннее — прокручивается
                        // в своей зоне, полоса прокрутки мигает на новом тексте, чтобы было видно, что есть ещё.
                        ViewThatFits(in: .vertical) {
                            words
                            ScrollView(.vertical) { words }
                                .scrollBounceBehavior(.basedOnSize)
                                .scrollIndicatorsFlash(trigger: say.key)
                        }
                        .frame(maxWidth: .infinity, maxHeight: scaledLineHeight * CGFloat(maxLines), alignment: .topLeading)
                    } else {
                        words
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: say.words.map { $0.map(\.text).joined() }.joined(separator: " ")))
            }

            if actionsBelow, say.showsRetry {
                WavePhoneFailureActions(say: say, actions: actions)
                    .padding(.top, CassetteSpacing.xs)
            }

            if !say.suggestions.isEmpty {
                if scrollsSuggestions {
                    ScrollView(.horizontal) {
                        HStack(spacing: CassetteSpacing.s) { suggestionButtons }
                    }
                    .scrollIndicators(.hidden)
                    .scrollClipDisabled()
                } else {
                    WaveWordFlow(spacing: CassetteSpacing.s, lineSpacing: CassetteSpacing.s) { suggestionButtons }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Длинная фраза в чипе обрезается по слову, в поле ложится целиком.
    nonisolated static func chipText(_ phrase: String, limit: Int = 34) -> String {
        guard phrase.count > limit else { return phrase }
        let head = phrase.prefix(limit)
        let cut = head.lastIndex(of: " ").map { head[..<$0] } ?? head
        return cut.trimmingCharacters(in: .whitespaces.union(.punctuationCharacters)) + "…"
    }

    private var suggestionButtons: some View {
        ForEach(say.suggestions, id: \.self) { s in
            Button { onSuggestion(s) } label: {
                HStack(spacing: 6) {
                    Text(verbatim: Self.chipText(s))
                    if say.suggestsRecent {
                        Image(systemName: "arrow.down.left")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(WaveColors.secondary)
                    }
                }
                .font(.cassetteWaveMeta)
                .foregroundStyle(WaveColors.label)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
                .frame(minHeight: 32)
                .background(WaveColors.fill, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(WaveCapsuleButtonStyle())
            .accessibilityLabel(Text(verbatim: s))
            .accessibilityHint(Text(verbatim: "Вставит в поле"))
        }
    }
}

/// «Дальше: Исполнитель «Трек»». Наведение подсвечивает его на карте.
struct WaveNextLine: View {
    let track: WaveTrack
    var onHoverRef: (String?) -> Void = { _ in }

    var body: some View {
        HStack(spacing: CassetteSpacing.xs) {
            Text(verbatim: "Дальше:")
                .foregroundStyle(WaveColors.secondary)
            Text(verbatim: WaveText.nextLine(track))
                .fontWeight(.semibold)
                .foregroundStyle(WaveColors.label)
                .onHover { onHoverRef($0 ? track.id : nil) }
        }
        .font(.cassetteWaveMeta)
        .lineLimit(1)
        .truncationMode(.tail)
    }
}

/// Поле «Скажи словами». Растёт по тексту до 4 строк, дальше прокрутка внутри;
/// «Отправить» и «Очистить» прижаты к нижней строке. Enter или ↑ — отправить, Esc — очистить, потом снять фокус.
struct WaveAskField: View {
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    let isAsking: Bool
    /// Почему сейчас не спросить (загрузка, сервер молчит); nil — можно.
    let blocked: String?
    var height: CGFloat = WaveMetrics.askHeight
    let onSubmit: (String) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var placeholder: String {
        blocked ?? "Скажи словами"
    }
    private var enabled: Bool { blocked == nil }

    var body: some View {
        HStack(alignment: .bottom, spacing: CassetteSpacing.s) {
            // На крупном шрифте место нужнее подсказке.
            if !typeSize.isAccessibilitySize {
                Image(systemName: "bubble.left")
                    .font(.system(size: 17))
                    .foregroundStyle(WaveColors.secondary)
                    .padding(.leading, CassetteSpacing.xs)
                    .frame(height: height)
            }
            // Подсказка своя: системная в поле на несколько строк переносится и раздувает пустое поле.
            // Пустой prompt, иначе iOS рисует метку поля второй подсказкой под своей; имя для VoiceOver
            // задано явно: с пустым prompt поле его теряет.
            TextField(text: $text, prompt: Text(verbatim: ""), axis: .vertical) {
                Text(verbatim: placeholder)
            }
            .accessibilityLabel(Text(verbatim: placeholder))
            .lineLimit(1...4)
            .textFieldStyle(.plain)
            .font(.cassetteWaveBody)
            .foregroundStyle(WaveColors.label)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(verbatim: placeholder)
                        .font(.cassetteWaveBody)
                        .foregroundStyle(WaveColors.secondary)
                        .lineLimit(1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .padding(.vertical, CassetteSpacing.m)
            .frame(minHeight: height)
            .focused(focused)
            .disabled(!enabled)
            .submitLabel(.send)
            .onSubmit(send)
            .onChange(of: text) { old, new in
                guard let fixed = Self.newlines(old: old, new: new) else { return }
                text = fixed.text
                if fixed.send { send() }
            }
            .onKeyPress(.escape) {
                if text.isEmpty { focused.wrappedValue = false } else { text = "" }
                return .handled
            }
            // Зоны нажатия 44 вплотную: значки стоят, как стояли, промах между ними не уходит в поле.
            HStack(spacing: 0) {
                if !text.isEmpty {
                    Button { text = "" } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(WaveColors.secondary)
                            .frame(width: 28, height: 28)
                            .cassetteHitTarget()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: "Очистить"))
                }
                Button(action: send) {
                    ZStack {
                        Circle().fill(WaveColors.label)
                        if isAsking {
                            ProgressView().controlSize(.small).tint(WaveColors.onLabel)
                        } else {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(WaveColors.onLabel)
                        }
                    }
                    .frame(width: WaveMetrics.sendSize, height: WaveMetrics.sendSize)
                    .cassetteHitTarget()
                }
                .buttonStyle(WavePressStyle())
                .disabled(trimmed.isEmpty || isAsking || !enabled)
                .opacity(trimmed.isEmpty && !isAsking ? 0 : isAsking ? 0.6 : 1)
                .accessibilityLabel(Text(verbatim: "Отправить"))
            }
            .frame(height: height)
        }
        .padding(.leading, CassetteSpacing.m)
        // Круг «Отправить» на прежнем месте: зона шире круга на (44 − sendSize) / 2 с каждой стороны.
        .padding(.trailing, max(0, (height - CassetteHitTarget.minimum) / 2))
        .frame(minHeight: height)
        // В одну строку капсула, выше — скруглённый прямоугольник с тем же радиусом.
        .background(Color.white.opacity(focused.wrappedValue ? 0.1 : 0.08), in: fieldShape)
        .overlay(fieldShape.strokeBorder(WaveColors.label.opacity(focused.wrappedValue ? 0.38 : 0), lineWidth: 2))
        .opacity(enabled ? 1 : 0.5)
        .animation(.easeOut(duration: 0.12), value: text.isEmpty)
        .animation(.easeOut(duration: 0.12), value: focused.wrappedValue)
    }

    /// В поле на несколько строк Return вставляет перенос: набранный Return отправляет, как в однострочном,
    /// а вставленный текст с переносами становится одной строкой и сам не уходит. nil — переносов нет.
    nonisolated static func newlines(old: String, new: String) -> (text: String, send: Bool)? {
        guard new.contains("\n") else { return nil }
        let typedReturn = new.count == old.count + 1
        return (new.replacingOccurrences(of: "\n", with: typedReturn ? "" : " "), typedReturn)
    }

    private var fieldShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: height / 2, style: .continuous)
    }

    private func send() {
        guard !trimmed.isEmpty, !isAsking, enabled else { return }
        onSubmit(trimmed)
    }
}

/// Капсула без фона с подсветкой при наведении.
struct WaveCapsuleButtonStyle: ButtonStyle {
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.04 : hovering ? 0.09 : 0)))
            .onHover { hovering = $0 }
    }
}

/// Ползунки «Только моё · Незнакомое» и «Похожие на эту ↔ Разные». Первый и точка на карте одно значение, курс x:
/// тянешь ползунок, едет и точка. На сервер уходит по отпусканию, а у VoiceOver и клавиш, где тяги нет, по каждому шагу.
struct WaveTuneControls: View {
    let data: WaveScreenData
    let tune: WaveTune
    let accent: Color
    /// Mac: два ползунка в строку.
    var horizontal = false
    /// Тянут ползунок курса: карта ведёт точку за ним без анимации.
    @Binding var isSteering: Bool
    let actions: WaveActions

    @State private var courseDraft: WavePoint?
    @State private var isDraggingCourse = false
    @State private var flowDraft: Double?
    @State private var isDraggingFlow = false

    var body: some View {
        let layout = horizontal ? AnyLayout(HStackLayout(alignment: .top, spacing: CassetteSpacing.xl))
                                : AnyLayout(VStackLayout(spacing: CassetteSpacing.m))
        let range = WaveMapLayout.courseRange(data.map?.bounds)
        let x = data.shownCourse?.x ?? 0.5
        let flow = flowDraft ?? tune.flow
        layout {
            row(leading: "Только моё", trailing: "Незнакомое", label: "Моё или незнакомое",
                spoken: Self.courseValue(x, in: range ?? 0...1), enabled: data.canSteer && range != nil,
                value: Binding(get: { x }, set: slideCourse), in: range ?? 0...1, step: stepCourse) { editing in
                isDraggingCourse = editing
                isSteering = editing
                if !editing, let draft = courseDraft {
                    courseDraft = nil
                    actions.setCourse(draft)
                }
            }
            row(leading: "Похожие на эту", trailing: "Разные", label: "Похожие или разные песни",
                spoken: Self.flowValue(flow), enabled: data.canSteer,
                value: Binding(get: { flow }, set: { value in
                    flowDraft = (value * 20).rounded() / 20   // шаг 5%: меньше лишних запросов
                    if !isDraggingFlow { commitFlow() }
                }), in: 0...1, step: stepFlow) { editing in
                isDraggingFlow = editing
                if !editing { commitFlow() }
            }
        }
        // Ответ сервера (или откат после ошибки) сменил ручку: ползунок встаёт на неё.
        .onChange(of: tune) { if !isDraggingFlow { flowDraft = nil } }
    }

    private func row(leading: String, trailing: String, label: String, spoken: String, enabled: Bool,
                     value: Binding<Double>, in range: ClosedRange<Double>,
                     step: @escaping (Double) -> Void, onEditing: @escaping (Bool) -> Void) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: CassetteSpacing.s) {
                Text(verbatim: leading)
                Spacer(minLength: 0)
                Text(verbatim: trailing)
            }
            // В листе iPhone размер постоянный, как у «Дальше»: на крупном шрифте подписи съели бы карту.
            // Голосом ползунки читаются целиком, подписи для VoiceOver скрыты.
            .font(horizontal ? .cassetteWaveMeta : .system(size: 13))
            .foregroundStyle(WaveColors.secondary)
            .lineLimit(1)
            .accessibilityHidden(true)
            Slider(value: value, in: range) {
                Text(verbatim: label)
            } onEditingChanged: { onEditing($0) }
            .labelsHidden()   // мак рисует подпись рядом с ползунком и сжимает его
            .tint(accent)
            // Шаг VoiceOver начинает тягу системного ползунка и не заканчивает: он применяет значение сразу.
            .accessibilityRepresentation {
                Slider(value: Binding(get: { value.wrappedValue }, set: step), in: range) { Text(verbatim: label) }
                    .accessibilityValue(Text(verbatim: spoken))
            }
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }

    private func slideCourse(to x: Double) {
        guard let course = courseDraft ?? data.shownCourse, x != course.x else { return }
        let point = WavePoint(x: x, y: course.y)
        guard isDraggingCourse else { return actions.setCourse(point) }
        courseDraft = point
        actions.setDraft(point)
    }

    func stepCourse(to x: Double) {
        guard let course = data.shownCourse, x != course.x else { return }
        actions.setCourse(WavePoint(x: x, y: course.y))
    }

    func stepFlow(to value: Double) {
        actions.setTune(WaveTune(flow: (value * 20).rounded() / 20))
    }

    private func commitFlow() {
        guard let flowDraft, flowDraft != tune.flow else { return }
        actions.setTune(WaveTune(flow: flowDraft))
    }

    /// Курс «как обычно» на сервере.
    nonisolated private static let usualX = 0.55

    /// Курс x словами: край хода, «как обычно» или в какую сторону от него.
    nonisolated static func courseValue(_ x: Double, in range: ClosedRange<Double>) -> String {
        let edge = (range.upperBound - range.lowerBound) * 0.05
        if x <= range.lowerBound + edge { return "только моё" }
        if x >= range.upperBound - edge { return "только незнакомое" }
        if abs(x - usualX) <= 0.05 { return "как обычно" }
        return x < usualX ? "больше моего" : "больше незнакомого"
    }

    nonisolated static func flowValue(_ v: Double) -> String {
        if v <= 0.1 { return "похожие на эту" }
        if v >= 0.9 { return "разные" }
        let percent = Int((v * 100).rounded())
        return "\(percent)% разных"
    }
}
