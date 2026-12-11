import SwiftUI

#if os(iOS)
/// iPhone, вкладка «Волна»: «Что включить?». Любимое вперемешку с другим, разных вайбов, под время
/// суток; тап по треку включает его, и волна идёт от него. «Скажи словами» и «Точнее» открывают лист курса.
struct WavePicksScreen: View {
    @Environment(\.appContainer) private var container

    var body: some View {
        if let container {
            WavePicksWired(container: container, model: container.waveModel)
        }
    }
}

private struct WavePicksWired: View {
    let container: AppContainer
    let model: WaveModel

    @Environment(ToastService.self) private var toasts
    @Environment(\.scenePhase) private var scenePhase
    @ScaledMetric(relativeTo: .body) private var scaledCover: CGFloat = 52
    /// На крупном шрифте обложка растёт не дальше 72: иначе съедает треть строки и название режется до пары слов.
    private var coverSize: CGFloat { min(scaledCover, 72) }
    @State private var sheet: Sheet?
    @State private var songToAddToPlaylist: DisplayableSong?
    @Environment(ArtworkImageCache.self) private var artworkImageCache
    @State private var loadedAt: Date?

    private enum Sheet: Identifiable {
        case ask, course
        var id: Self { self }
    }

    /// Вернулся в приложение через столько: подборка уже про другое время, новая.
    private static let staleAfter: TimeInterval = 30 * 60

    var body: some View {
        List {
            subtitleRow
            steerRow
            content
        }
        .listStyle(.plain)
        .navigationTitle(Text(verbatim: "Что включить?"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await reload() } } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(model.picksPhase == .loading)
                .accessibilityLabel(Text(verbatim: "Другие треки"))
            }
        }
        .refreshable { await reload() }
        .task {
            async let prepared: Void = model.prepare()
            if model.picks.isEmpty { await reload() }
            await prepared
        }
        // Новый пароль сохранён: подборка, не загрузившаяся со старым, грузится заново.
        .onChange(of: container.serverState.credentialsRevision) { Task { await reload() } }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, let loadedAt, Date().timeIntervalSince(loadedAt) > Self.staleAfter else { return }
            Task { await reload() }
        }
        .sheet(item: $sheet) { sheet in
            WaveCourseSheetHost(focusesAsk: sheet == .ask, startsOnSteer: true)
        }
        .sheet(item: $songToAddToPlaylist) { song in
            AddToPlaylistSheet(song: song)
                .environment(artworkImageCache)
        }
    }

    // MARK: - Шапка

    /// Строкой списка, а не navigationSubtitle: на крупном шрифте переносится, а не режется, и есть на iOS 18.
    private var subtitleRow: some View {
        Text(verbatim: subtitle)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
    }

    /// «Скажи словами» во всю ширину и «Точнее»: оба открывают лист курса.
    private var steerRow: some View {
        HStack(spacing: CassetteSpacing.s) {
            Button { sheet = .ask } label: {
                Label { Text(verbatim: "Скажи словами") } icon: { Image(systemName: "mic") }
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 4)
                    .frame(minHeight: 44)
                    .background(CassetteColors.backgroundSecondary, in: pillShape)
                    .contentShape(pillShape)
            }
            .accessibilityHint(Text(verbatim: "Описать, что хочется послушать"))
            Button { sheet = .course } label: {
                // Не Label: в строке List он терял подпись, и значок стоял криво со сдвигом влево.
                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3")
                    Text(verbatim: "Точнее")
                }
                    .fontWeight(.semibold)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(CassetteColors.backgroundSecondary, in: pillShape)
                    .contentShape(pillShape)
            }
            .accessibilityHint(Text(verbatim: "Курс волны на карте и ручки"))
        }
        .buttonStyle(.plain)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: CassetteSpacing.xs, leading: 16, bottom: CassetteSpacing.s, trailing: 16))
    }

    /// В одну строку капсула, на крупном шрифте в две — скруглённый прямоугольник с тем же радиусом.
    private var pillShape: RoundedRectangle { RoundedRectangle(cornerRadius: 22, style: .continuous) }

    private var subtitle: String {
        if model.isPlayingWave, let label = model.pendingCourse?.label ?? model.state?.course.label, !label.isEmpty {
            return label.hasPrefix("от ") ? "Волна идёт \(label)" : "Волна · \(label)"
        }
        return "\(WavePicksText.moment(Date())) · волна пойдёт от трека"  // check-ru: ok (имена в подстановке)
    }

    // MARK: - Список и состояния

    @ViewBuilder
    private var content: some View {
        if !model.picks.isEmpty {
            ForEach(model.picks) { pick in
                row(pick)
            }
        } else {
            switch model.picksPhase {
            case .failed(let message):
                stateRow(message, showsShuffle: true)
            case .ready:
                stateRow("Пока нечего предложить. Обнови или скажи словами, что хочется.", showsShuffle: false)
            case .idle, .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 200)
                    .listRowSeparator(.hidden)
            }
        }
    }

    private func stateRow(_ message: String, showsShuffle: Bool) -> some View {
        VStack(spacing: CassetteSpacing.m) {
            Text(verbatim: message)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button { Task { await reload() } } label: {
                Text(verbatim: "Повторить").fontWeight(.semibold)
            }
            .buttonStyle(.borderedProminent)
            if showsShuffle {
                Button { shuffleLibrary() } label: {
                    Text(verbatim: "Перемешать медиатеку")
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, CassetteSpacing.xxl)
        .listRowSeparator(.hidden)
    }

    private func row(_ pick: WavePick) -> some View {
        let isCurrent = model.isPlayingWave && model.current?.id == pick.id
        let isPlaying = isCurrent && container.playerState.playbackState == .playing
        // Текущий на паузе: тап снимает с паузы, волна не перезапускается.
        let start = {
            guard !isPlaying else { return }
            HapticFeedback.light.trigger()
            Task { if isCurrent { await container.playerService.resume() } else { await model.play(pick: pick) } }
        }
        return Button(action: start) {
            HStack(spacing: 12) {
                WaveCover(id: pick.track.coverId, size: coverSize, cornerRadius: 8)
                    .overlay {
                        if isCurrent {
                            RoundedRectangle(cornerRadius: 8)
                                .fill(.black.opacity(0.45))
                            Image(systemName: "waveform")
                                .font(.system(size: coverSize * 0.4, weight: .semibold))
                                .foregroundStyle(.white)
                                .symbolEffect(.variableColor.iterative, isActive: isPlaying)
                        }
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: WavePicksText.clean(pick.track.title))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(isCurrent ? CassetteColors.accent : .primary)
                    HStack(spacing: 4) {
                        if pick.loved {
                            Image(systemName: "star.fill")
                                .font(.caption2)
                                .accessibilityHidden(true)
                        }
                        Text(verbatim: "\(pick.track.artist) · \(pick.reason)")
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Долгое нажатие: пункты трека, как в остальных списках; «Слушать» включает волну от него, как тап.
        .contextMenu {
            SongMenuItems(song: pick.track.displayableSong,
                          isFavorite: container.favoritesService.isFavorite(itemType: .song, itemId: pick.id),
                          onPlay: start, onAddToPlaylist: { songToAddToPlaylist = $0 })
        }
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(pick.track.title), \(pick.track.artist), \(pick.reason)"))
        .accessibilityHint(Text(verbatim: isPlaying ? "Играет" : isCurrent ? "На паузе, включить" : "Включить, волна пойдёт от этого трека"))
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: - Действия

    /// Новая подборка. Не пришла, а старая на экране: старая остаётся, ошибка тостом.
    private func reload() async {
        let hadPicks = !model.picks.isEmpty
        await model.loadPicks()
        if case .failed(let message) = model.picksPhase, hadPicks {
            toasts.showError(message)
        } else if model.picksPhase == .ready {
            loadedAt = Date()
        }
    }

    private func shuffleLibrary() {
        let player = container.playerService
        Task {
            do { try await player.playSmartShuffle() } catch {
                toasts.showError(SmartShuffleControl.errorMessage(from: error))
            }
        }
    }
}

/// Тексты экрана подборки (отдельно, чтобы тесты их видели).
enum WavePicksText {
    /// «Понедельник, вечер».
    static func moment(_ date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEEE"
        let day = formatter.string(from: date)
        let part = switch calendar.component(.hour, from: date) {
        case 5..<12: "утро"
        case 12..<18: "день"
        case 18..<23: "вечер"
        default: "ночь"
        }
        return day.prefix(1).uppercased() + day.dropFirst() + ", " + part
    }

    /// Хвосты переизданий («(2011 Remaster)», « - Remastered 2009») в строке не нужны.
    static func clean(_ title: String) -> String {
        let cleaned = title
            .replacingOccurrences(of: #"\s*[\(\[][^\)\]]*remaster[^\)\]]*[\)\]]"#, with: "",
                                  options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s+-\s+[^-]*remaster.*$"#, with: "",
                                  options: [.regularExpression, .caseInsensitive])
        return cleaned.isEmpty ? title : cleaned
    }
}
#endif
