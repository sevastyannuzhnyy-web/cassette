import SwiftUI

#if os(iOS)
/// Как вайбы стоят на «Что включить?», пока Сева не выбрал один вид: полка обложек или капсулы.
/// Аргумент запуска `-wave.vibeEntry chips` для снимков варианта.
enum WaveVibeEntry: String {
    case shelf, chips

    static var current: WaveVibeEntry {
        UserDefaults.standard.string(forKey: "wave.vibeEntry").flatMap(WaveVibeEntry.init) ?? .shelf
    }
}

/// Обложки вайба 2×2: его настоящая музыка вместо цветной плашки. Меньше четырёх — повторяются по кругу.
struct WaveVibeMosaic: View {
    let covers: [String]
    let size: CGFloat
    var cornerRadius: CGFloat = 12

    var body: some View {
        let cell = (size - 2) / 2
        Group {
            if covers.count < 2 {
                if let id = covers.first {
                    WaveCover(id: id, size: size, cornerRadius: 0)
                } else {
                    Rectangle().fill(CassetteColors.backgroundSecondary)
                        .overlay { Image(systemName: "waveform").foregroundStyle(.secondary) }
                }
            } else {
                Grid(horizontalSpacing: 2, verticalSpacing: 2) {
                    GridRow {
                        WaveCover(id: covers[0], size: cell, cornerRadius: 0)
                        WaveCover(id: covers[1], size: cell, cornerRadius: 0)
                    }
                    GridRow {
                        WaveCover(id: covers[2 % covers.count], size: cell, cornerRadius: 0)
                        WaveCover(id: covers[3 % covers.count], size: cell, cornerRadius: 0)
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// Карточка вайба: обложки, название, главные исполнители. Выбранный помечен значком волны на обложках,
/// включающийся крутит ожидание. horizontal: строкой, обложки слева (лист на крупном шрифте).
struct WaveVibeCard: View {
    let vibe: WaveVibe
    let size: CGFloat
    let isCurrent: Bool
    let isPending: Bool
    var horizontal = false
    let action: () -> Void

    var body: some View {
        let layout = horizontal ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
        Button(action: action) {
            layout {
                WaveVibeMosaic(covers: vibe.covers, size: size)
                    .overlay {
                        if isCurrent || isPending {
                            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.45))
                            if isPending {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "waveform")
                                    .font(.system(size: size * 0.24, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                        }
                    }
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: vibe.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isCurrent ? CassetteColors.accent : .primary)
                        .lineLimit(2)
                    // Столько исполнителей, сколько влезает целиком: обрезанное имя ни о чём не говорит.
                    ViewThatFits(in: .horizontal) {
                        ForEach(Array(stride(from: vibe.artists.count, through: 1, by: -1)), id: \.self) { n in
                            Text(verbatim: vibe.artists.prefix(n).joined(separator: ", ")).fixedSize()
                        }
                        Text(verbatim: vibe.artists.first ?? "").fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: horizontal ? .infinity : size, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(vibe.title): \(vibe.artists.joined(separator: ", "))"))
        .accessibilityHint(Text(verbatim: isCurrent ? "Волна идёт в этом вайбе" : "Включить волну в этом вайбе"))
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

/// Вариант A: полка карточек вайбов поперёк экрана, тап = волна сразу в вайбе.
struct WaveVibeShelf: View {
    let model: WaveModel
    @ScaledMetric(relativeTo: .body) private var scaledSize: CGFloat = 104

    var body: some View {
        let size = min(scaledSize, 150)
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(model.vibes) { vibe in
                    WaveVibeCard(vibe: vibe, size: size, isCurrent: model.isPlayingWave && model.currentVibeId == vibe.id,
                                 isPending: model.pendingVibeId == vibe.id) {
                        start(vibe)
                    }
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
    }

    private func start(_ vibe: WaveVibe) {
        guard model.pendingVibeId == nil else { return }
        HapticFeedback.light.trigger()
        Task { await model.play(vibe: vibe) }
    }
}

/// Вариант B: капсулы с названиями, выбранная залита акцентом.
struct WaveVibeChips: View {
    let model: WaveModel

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(model.vibes) { vibe in
                    let isCurrent = model.isPlayingWave && model.currentVibeId == vibe.id
                    Button {
                        guard model.pendingVibeId == nil else { return }
                        HapticFeedback.light.trigger()
                        Task { await model.play(vibe: vibe) }
                    } label: {
                        HStack(spacing: 6) {
                            if model.pendingVibeId == vibe.id { ProgressView().controlSize(.mini) }
                            Text(verbatim: vibe.title).lineLimit(1)
                        }
                        .font(.subheadline.weight(.semibold))
                        // Выбранная тонирована, как tinted-кнопка: на сплошном акценте белый текст в тёмной теме 2.8:1.
                        .foregroundStyle(isCurrent ? CassetteColors.accentForeground : Color.primary)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 36)
                        .background(isCurrent ? CassetteColors.accentBackground : CassetteColors.backgroundSecondary, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isCurrent ? .isSelected : [])
                    .accessibilityHint(Text(verbatim: "Включить волну в этом вайбе"))
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
    }
}

/// Лист «Вайб» из плеера: все вайбы сеткой; тап включает и закрывает лист.
struct WaveVibeSheet: View {
    let model: WaveModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var scaledSize: CGFloat = 160

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                // На крупном шрифте строки с обложками слева: в две колонки текст не помещается, а мозаика
                // во всю ширину оставляла на экране один вайб.
                let rows = typeSize.isAccessibilitySize
                let size = rows ? 96 : min(scaledSize, (geo.size.width - 16 * 3) / 2)
                ScrollView {
                    if model.vibes.isEmpty {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                    } else {
                        LazyVGrid(columns: rows ? [GridItem(.flexible(), alignment: .leading)]
                                                : [GridItem(.adaptive(minimum: size), spacing: 16, alignment: .top)],
                                  alignment: .leading, spacing: 20) {
                            ForEach(model.vibes) { vibe in
                                WaveVibeCard(vibe: vibe, size: size,
                                             isCurrent: model.isPlayingWave && model.currentVibeId == vibe.id,
                                             isPending: model.pendingVibeId == vibe.id, horizontal: rows) {
                                    guard model.pendingVibeId == nil else { return }
                                    HapticFeedback.light.trigger()
                                    Task {
                                        await model.play(vibe: vibe)
                                        dismiss()
                                    }
                                }
                            }
                        }
                        .padding(16)
                    }
                }
            }
            .navigationTitle(Text(verbatim: "Вайб"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {   // как у остальных листов плеера
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel(Text(verbatim: "Закрыть"))
                }
            }
            .task { await model.loadVibes() }
        }
    }
}
#endif
