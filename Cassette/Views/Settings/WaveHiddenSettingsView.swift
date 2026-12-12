import SwiftUI

/// Раздел «Волна» в Настройках: строка «Не ставлю в волну · N», внутри — что убрано из волны, свайп «Вернуть».
/// Без сервера волны раздела нет.
struct WaveSettingsSection: View {
    @Environment(\.appContainer) private var container
    #if os(macOS)
    @State private var showsList = false
    #endif

    var body: some View {
        if let model = container?.waveModel, model.isAvailable {
            Section {
                row(model)
            } header: {
                Text(verbatim: "Волна")
            }
            .task { await model.loadHiddenList() }
        }
    }

    private func title(_ model: WaveModel) -> String {
        guard let count = model.hiddenList?.count else { return "Не ставлю в волну" }
        return "Не ставлю в волну · \(count)"
    }

    @ViewBuilder
    private func row(_ model: WaveModel) -> some View {
        #if os(iOS)
        NavigationLink {
            WaveHiddenListView(model: model)
        } label: {
            Label {
                Text(verbatim: title(model))
            } icon: {
                SettingsIcon(systemImage: "eye.slash", color: .gray)
            }
        }
        #else
        Button {
            showsList = true
        } label: {
            LabeledContent {
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            } label: {
                Text(verbatim: title(model))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showsList) {
            NavigationStack {
                WaveHiddenListView(model: model)
            }
            .frame(minWidth: 420, minHeight: 380)
        }
        #endif
    }
}

/// Список «Не ставлю в волну» (GET /hidden): песни и исполнители. «Вернуть» снимает скрытие на сервере.
struct WaveHiddenListView: View {
    let model: WaveModel
    @State private var unhideFailed = false
    #if os(macOS)
    @Environment(\.dismiss) private var dismiss
    #endif

    var body: some View {
        content
            .navigationTitle(Text(verbatim: "Не ставлю в волну"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .task { await model.loadHiddenList() }
            .alert(Text(verbatim: "Не удалось вернуть в волну"), isPresented: $unhideFailed) {
                Button { } label: { Text(verbatim: "ОК") }
            } message: {
                Text(verbatim: "Сервер волны не ответил. Попробуй ещё раз.")
            }
            #if os(macOS)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Text(verbatim: "Готово") }
                }
            }
            #endif
    }

    /// На Mac меню у ⊘ открывает правый клик, на iPhone долгое нажатие.
    #if os(macOS)
    private static let emptyHint: LocalizedStringKey = "Правый клик по ⊘ в плеере волны убирает песню или исполнителя."
    #else
    private static let emptyHint: LocalizedStringKey = "Долгое нажатие на ⊘ в плеере волны убирает песню или исполнителя."
    #endif

    @ViewBuilder
    private var content: some View {
        if let list = model.hiddenList {
            if list.count == 0 {
                EmptyStateView(systemImage: "eye.slash", title: "Пока пусто", subtitle: Self.emptyHint)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                hiddenList(list)
            }
        } else if case .failed(let message) = model.hiddenListPhase {
            EmptyStateView(systemImage: "wifi.exclamationmark", title: "Не удалось загрузить",
                           subtitle: LocalizedStringKey(message),
                           action: .init(label: "Повторить") { Task { await model.loadHiddenList() } })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func hiddenList(_ list: WaveHiddenList) -> some View {
        List {
            if !list.songs.isEmpty {
                Section {
                    ForEach(list.songs) { song in
                        songRow(song)
                            .modifier(ReturnActions { unhide(.song(id: song.id)) })
                    }
                } header: {
                    Text(verbatim: "Песни")
                }
            }
            if !list.artists.isEmpty {
                Section {
                    ForEach(list.artists) { artist in
                        LabeledContent {
                            Text(verbatim: WaveHideText.until(artist.until))
                        } label: {
                            Text(verbatim: artist.name)
                        }
                        .modifier(ReturnActions { unhide(.artist(name: artist.name)) })
                    }
                } header: {
                    Text(verbatim: "Исполнители")
                }
            }
        }
        .animation(.default, value: list)
        .refreshable { await model.loadHiddenList() }
    }

    private func songRow(_ song: WaveTrack) -> some View {
        HStack(spacing: CassetteSpacing.m) {
            WaveCover(id: song.coverId, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: song.title)
                Text(verbatim: song.artist)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    private func unhide(_ target: WaveHideTarget) {
        Task {
            if await !model.unhide(target) { unhideFailed = true }
        }
    }
}

/// «Вернуть» у строки: свайп и, для мыши и VoiceOver, контекстное меню и действие.
private struct ReturnActions: ViewModifier {
    let action: () -> Void

    func body(content: Content) -> some View {
        content
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button(action: action) {
                    Label { Text(verbatim: "Вернуть") } icon: { Image(systemName: "arrow.uturn.backward") }
                }
                .tint(Color.cassetteAccent)
            }
            .contextMenu {
                Button(action: action) {
                    Label { Text(verbatim: "Вернуть в волну") } icon: { Image(systemName: "arrow.uturn.backward") }
                }
            }
            .accessibilityAction(named: Text(verbatim: "Вернуть")) { action() }
    }
}
