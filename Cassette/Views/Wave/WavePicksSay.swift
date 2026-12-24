import SwiftUI

/// Что волна говорит на широком экране «Что включить?»: одна строка под полем. Те же слова, что у WaveSay;
/// «почему эта песня» и «начну с …» остаются экрану волны. nil — сказать нечего.
struct WavePicksSay: Equatable {
    enum Mark { case none, failure, spinner }

    let text: String
    var mark: Mark = .none
    /// Ответ и ошибка бывают длиннее строки: целиком по нажатию.
    var opensWhole = false
    var showsRetry = false
    var showsShuffle = false
    var showsReset = false

    static func make(_ data: WaveScreenData, isDragging: Bool) -> WavePicksSay? {
        let say = WaveSay.make(data, isDragging: isDragging, suggesting: false)
        let words = say.words.map { $0.map(\.text).joined() }.joined(separator: " ")
        if data.failure != nil {
            return WavePicksSay(text: words, mark: .failure, opensWhole: true,
                                showsRetry: say.showsRetry, showsShuffle: say.showsShuffle)
        }
        if say.mark == .spinner {
            return WavePicksSay(text: words.isEmpty ? say.label : words, mark: .spinner)
        }
        if isDragging, data.draft != nil {
            return words.isEmpty ? nil : WavePicksSay(text: "\(say.label): \(words)")
        }
        if data.pendingCourse != nil {
            return WavePicksSay(text: "Курс · \(WaveCourseText.label(data))")
        }
        let showsReset = data.state.map { !$0.isDefault } ?? false
        if let answer = data.state?.answer, !answer.isEmpty {
            return WavePicksSay(text: words, opensWhole: true, showsReset: showsReset)
        }
        return showsReset ? WavePicksSay(text: "Курс · \(WaveCourseText.label(data))", showsReset: true) : nil
    }
}

/// Строка под полем: ответ волны или почему курс не задать. Место занято и пустой, полка под ней не прыгает.
struct WavePicksSayLine: View {
    let say: WavePicksSay?
    let feed: WavePicksFeed
    let actions: WaveActions

    @State private var isShowingWhole = false

    var body: some View {
        HStack(spacing: CassetteSpacing.s) {
            if let say {
                line(say)
            } else {
                WavePicksNotice(feed: feed)
            }
            Spacer(minLength: 0)
        }
        .font(Self.font)
        .frame(height: height)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    #if os(macOS)
    private static let font = Font.system(size: 13)
    private let height: CGFloat = 36
    #else
    private static let font = Font.footnote
    @ScaledMetric(relativeTo: .footnote) private var height = CassetteHitTarget.minimum
    #endif

    @ViewBuilder
    private func line(_ say: WavePicksSay) -> some View {
        switch say.mark {
        case .failure:
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(CassetteColors.accent)
                .accessibilityHidden(true)
        case .spinner:
            ProgressView().controlSize(.small)
        case .none:
            EmptyView()
        }
        if say.opensWhole {
            Button { isShowingWhole = true } label: { text(say).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .popover(isPresented: $isShowingWhole, arrowEdge: .opensBelow) {
                    Text(verbatim: say.text)
                        .font(Self.font)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(width: 300, alignment: .leading)
                        .padding(CassetteSpacing.l)
                        .presentationCompactAdaptation(.popover)
                }
        } else {
            text(say)
        }
        if say.showsRetry { button("Повторить", action: actions.retry) }
        if say.showsShuffle {
            ViewThatFits(in: .horizontal) {
                button("Перемешать медиатеку", action: actions.shuffleLibrary)
                button("Перемешать", action: actions.shuffleLibrary)
            }
        }
        if say.showsReset { button("Как обычно", action: actions.reset) }
    }

    private func text(_ say: WavePicksSay) -> some View {
        Text(verbatim: say.text)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.tail)
    }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title)
                .fontWeight(.semibold)
                .foregroundStyle(CassetteColors.accent)
                .lineLimit(1)
                .fixedSize()
                .frame(height: height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
