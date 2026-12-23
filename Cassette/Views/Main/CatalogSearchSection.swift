// В App Store поиска по чужим каталогам нет: сборка с MOOZIG_STORE его не содержит.
#if !MOOZIG_STORE
import SwiftUI

/// Песни из Яндекс Музыки и Apple Music под результатами библиотеки: тап качает песню на сервер и включает её.
/// Своя вью: наблюдения модели не должны попадать в body SearchView (см. предупреждение там).
struct CatalogSearchSection: View {
    let model: SongFetchModel
    /// Библиотека ничего не нашла: пустой каталог тогда даёт общее «Ничего не нашлось».
    let libraryEmpty: Bool
    /// Песни, которые уже показаны выше в результатах библиотеки.
    let hiddenSongIds: Set<String>

    static let title: LocalizedStringKey = "Яндекс Музыка и Apple Music"

    var body: some View {
        switch model.search {
        case .idle:   // каталогов нет (офлайн, сервер без сервиса): пустая библиотека говорит сама
            if libraryEmpty {
                EmptyStateView(systemImage: "magnifyingglass", title: "Ничего не нашлось")
                    .listRowSeparator(.hidden)
            }
        case .loading:
            SearchResultsSection(Self.title, spinner: true) {
                EmptyView()
            }
        case .failed:
            SearchResultsSection(Self.title) {
                HStack {
                    Text("Каталоги не ответили")
                        .font(.cassetteCaption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Повторить") { Task { await model.retrySearch() } }
                        .buttonStyle(.borderless)
                        .font(.cassetteBody)
                }
                .listRowSeparator(.hidden)
            }
        case .results(let all, let refreshing):
            let tracks = all.filter { $0.songId.map { !hiddenSongIds.contains($0) } ?? true }
            if !tracks.isEmpty {
                SearchResultsSection(Self.title, dimmed: refreshing, spinner: refreshing) {
                    ForEach(tracks) { track in
                        CatalogTrackRow(track: track, row: model.rows[track.id]) {
                            Task { await model.cancel(track) }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { model.tap(track) }
                    }
                }
            } else if libraryEmpty, !refreshing {
                EmptyStateView(systemImage: "magnifyingglass", title: "Ничего не нашлось")
                    .listRowSeparator(.hidden)
            }
        }
    }
}

private struct CatalogTrackRow: View {
    let track: CatalogTrack
    let row: SongFetchModel.Row?
    let onCancel: () -> Void

    private var isActive: Bool { [.queued, .downloading, .importing].contains(row) }

    /// Альбом у нескачанной: по нему отличают студийную версию от концертной.
    private var subtitle: String {
        if row == .failed { return "Не скачалось" }
        return track.songId != nil ? track.artist : [track.artist, track.album].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Состояние глазами видно по кольцу и стрелке справа, словами его слышит только VoiceOver.
    private var spokenState: String {
        switch row {
        case .queued: "В очереди"
        case .downloading: "Скачиваю на сервер"
        case .importing: "Добавляю в библиотеку"
        case .ready: "В библиотеке"
        case .failed: "Не скачалось. Нажми, чтобы повторить"
        case nil: track.songId != nil ? "В библиотеке" : ""
        }
    }

    var body: some View {
        HStack(spacing: CassetteSpacing.s) {
            AsyncImage(url: track.cover) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    ZStack {
                        Color.secondary.opacity(0.15)
                        Image(systemName: "music.note").foregroundStyle(.secondary)
                    }
                }
            }
            .frame(width: 44, height: 44)
            .cassetteCoverStyle(cornerRadius: CassetteCornerRadius.standard)

            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.cassetteCellTitle)
                    .cassetteTitleLines()
                Text(subtitle)
                    .font(.cassetteCaption)
                    .foregroundStyle(row == .failed ? Color.red : Color.secondary)
                    .cassetteSubtitleLines()
            }
            .accessibilityElement(children: .combine)
            .accessibilityValue(Text(verbatim: spokenState))

            Spacer(minLength: 0)

            if isActive {
                Button(action: onCancel) {
                    DownloadStopRing()
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Отменить загрузку")
            } else if row == .failed {
                Image(systemName: "arrow.clockwise")
                    .foregroundStyle(Color.cassetteAccent)
                    .accessibilityHidden(true)
            } else if row == nil, track.songId == nil {
                Image(systemName: "arrow.down.circle")
                    .font(.title3)
                    .foregroundStyle(Color.cassetteAccent)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 44)
    }
}

/// Загрузка идёт: крутящееся кольцо, квадрат в середине — стоп (как загрузка в App Store).
private struct DownloadStopRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spinning = false
    /// Растёт с крупным шрифтом вместе со стрелкой «скачать» соседних строк.
    @ScaledMetric(relativeTo: .title3) private var size: CGFloat = 22

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.secondary.opacity(0.3), lineWidth: 2)
            Circle()
                .trim(from: 0, to: 0.3)
                .stroke(Color.cassetteAccent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(spinning ? 360 : 0))
                .animation(reduceMotion ? nil : .linear(duration: 1).repeatForever(autoreverses: false), value: spinning)
            RoundedRectangle(cornerRadius: 1.5)
                .fill(Color.cassetteAccent)
                .frame(width: size / 3, height: size / 3)
        }
        .frame(width: size, height: size)
        .onAppear { spinning = true }
    }
}
#endif
