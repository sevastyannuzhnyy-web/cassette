// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

struct SettingsView: View {
    @Environment(\.appContainer) private var container
    @State private var downloadsVM: DownloadsViewModel?

    var body: some View {
        Group {
            if let downloadsVM {
                form(downloadsVM: downloadsVM)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .cassetteContentWidth()
        .navigationTitle("Settings")
        // Built in onAppear, not the task: the form is then there from the first frame of the push
        // instead of a spinner the content later replaces.
        .onAppear {
            guard downloadsVM == nil, let container else { return }
            downloadsVM = DownloadsViewModel(
                modelContainer: container.modelContainer,
                downloadService: container.downloadService,
                serverState: container.serverState
            )
        }
        .task {
            await downloadsVM?.loadData()
        }
    }

    private func form(downloadsVM: DownloadsViewModel) -> some View {
        Form {
            DownloadsSectionView(vm: downloadsVM)
            CacheSectionView()
            ReplayGainSettingsSection()
            CrossfadeSettingsSection()
            WaveSettingsSection()
            serverSection()
            integrationsSection()
            aboutSection()
            KofiSupportSection()
            SupportersSection()
        }
        .formStyle(.grouped)
        .refreshable {
            await downloadsVM.loadData()
        }
    }

    // MARK: - Sections

    private func serverSection() -> some View {
        Section("Server") {
            if let server = container?.serverState.activeServer,
               let serverService = container?.serverService {
                NavigationLink {
                    EditServerDestinationView(server: server, serverService: serverService)
                } label: {
                    Label {
                        Text("Server Configuration")
                    } icon: {
                        SettingsIcon(systemImage: "server.rack")
                    }
                }
            } else {
                Text("No server configured.")
                    .foregroundStyle(.secondary)
            }
            // TODO(v1.x): multi-server management (add / remove / switch servers)
        }
    }

    private func integrationsSection() -> some View {
        Section("Integrations") {
            NavigationLink {
                ListenBrainzSettingsView()
            } label: {
                Label {
                    Text("ListenBrainz")
                } icon: {
                    SettingsIcon(systemImage: "link.circle")
                }
            }
            NavigationLink {
                AudioMuseSettingsView()
            } label: {
                Label {
                    Text("AudioMuse")
                } icon: {
                    SettingsIcon(systemImage: "waveform.badge.magnifyingglass")
                }
            }
            NavigationLink {
                ExternalProvidersSettingsView()
            } label: {
                Label {
                    Text("Open Releases In")
                } icon: {
                    SettingsIcon(systemImage: "arrow.up.right.square")
                }
            }
        }
    }

    private func aboutSection() -> some View {
        Section("About") {
            LabeledContent {
                Text("Moozig")
            } label: {
                Label {
                    Text("App")
                } icon: {
                    SettingsIcon(systemImage: "info.circle.fill")
                }
            }
            LabeledContent("Version") {
                Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—")
            }
            LabeledContent("License") {
                Text("Mozilla Public License 2.0")
            }
            LabeledContent("SwiftSonic") {
                Text("MIT License — MathieuDubart")
            }
            LabeledContent("AudioStreaming") {
                Button("MIT License — dimitris-c") {
                    ExternalLinkOpener.open(CassetteURLs.audioStreaming)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
            }
            Button("View on GitHub") {
                ExternalLinkOpener.open(CassetteURLs.cassette)
            }
            Link("Send Feedback / Report a Bug", destination: URL(string: "mailto:support@getcassette.app?subject=Feedback%20%2F%20Bug%20Report")!)
        }
    }
}

// MARK: - Shared icon component

/// One quiet glyph per row: the accent is left to chosen values and switches.
struct SettingsIcon: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.body)
            .foregroundStyle(.secondary)
            .frame(minWidth: 28)
            // Decorative: the row's text names the setting.
            .accessibilityHidden(true)
    }
}

/// Destructive row in a group of its own: red text, a spinner at the trailing edge while the action
/// runs, so the title does not move.
struct SettingsDestructiveButton: View {
    let title: LocalizedStringKey
    let isWorking: Bool
    let action: () -> Void

    var body: some View {
        Button(role: .destructive, action: action) {
            HStack {
                Text(isWorking ? "Clearing…" : title)
                    .foregroundStyle(isWorking ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
                Spacer()
                if isWorking {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .contentShape(Rectangle())
        }
        .disabled(isWorking)
    }
}

// MARK: - Cache section

struct CacheSectionView: View {
    @Environment(\.appContainer) private var container
    @State private var usedBytes: Int64 = 0
    @State private var trackCount: Int = 0
    @State private var isClearing: Bool = false
    @State private var isClearingArtwork: Bool = false
    @State private var artworkCleared: Bool = false

    private var cacheSettings: CacheSettings? { container?.cacheSettings }

    var body: some View {
        let maxTracks = cacheSettings?.maxTracks ?? 10

        Section {
            LabeledContent {
                Text(usageDescription(maxTracks: maxTracks))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            } label: {
                Label {
                    Text("Used")
                } icon: {
                    SettingsIcon(systemImage: "externaldrive.fill")
                }
            }

            if let cacheSettings {
                Stepper(
                    value: Binding(
                        get: { cacheSettings.maxTracks },
                        set: { cacheSettings.maxTracks = max(1, min(10, $0)) }
                    ),
                    in: 1...10
                ) {
                    // The Label is the row's direct label, so its icon and title sit on the same
                    // columns as the other rows; wrapped in an HStack it was shifted.
                    Label {
                        HStack {
                            Text("Max tracks")
                            Spacer()
                            Text("\(maxTracks)")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                                .font(.body.weight(.medium))
                        }
                    } icon: {
                        SettingsIcon(systemImage: "tray.full.fill")
                    }
                }
            }

            if let cacheSettings {
                Picker(selection: Binding<CacheFormat>(
                    get: { cacheSettings.cacheFormat },
                    set: { newValue in cacheSettings.cacheFormat = newValue }
                )) {
                    ForEach(CacheFormat.allCases) { format in
                        Text(format.displayName).tag(format)
                    }
                } label: {
                    Label {
                        Text("Format")
                    } icon: {
                        SettingsIcon(systemImage: "waveform")
                    }
                }
                .pickerStyle(.menu)
            }

            if let cacheSettings {
                Toggle(isOn: Binding(
                    get: { cacheSettings.cacheOverCellular },
                    set: { cacheSettings.cacheOverCellular = $0 }
                )) {
                    Label {
                        Text("Use cellular data")
                    } icon: {
                        SettingsIcon(systemImage: "antenna.radiowaves.left.and.right")
                    }
                }
            }

        } header: {
            Text("Cache")
        } footer: {
            Text("Cached tracks let recently-played music load instantly without re-fetching from the server. Cache is automatic, sliding window — the oldest track is replaced when the limit is reached.")
        }
        .task {
            await refreshUsage()
        }
        .onChange(of: cacheSettings?.maxTracks) { _, newValue in
            guard let newValue else { return }
            Task {
                await container?.audioStreamCache.setMaxTracks(newValue)
                await refreshUsage()
            }
        }

        if hasCachedTracks || !artworkCleared {
            Section {
                if hasCachedTracks {
                    SettingsDestructiveButton(title: "Clear cache", isWorking: isClearing) {
                        Task { await clearCache() }
                    }
                }
                if !artworkCleared {
                    SettingsDestructiveButton(title: "Clear artwork cache", isWorking: isClearingArtwork) {
                        Task { await clearArtworkCache() }
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private var hasCachedTracks: Bool { usedBytes > 0 || trackCount > 0 }

    private func usageDescription(maxTracks: Int) -> String {
        let bytesString = ByteCountFormatter.string(fromByteCount: usedBytes, countStyle: .file)
        return "\(bytesString) · \(trackCount) из \(maxTracks) песен"
    }

    private func refreshUsage() async {
        guard let container else { return }
        let bytes = await container.audioStreamCache.usedBytes
        let count = await container.audioStreamCache.trackCount
        usedBytes = bytes
        trackCount = count
    }

    private func clearCache() async {
        guard let container else { return }
        isClearing = true
        defer { isClearing = false }
        await container.audioStreamCache.clearAll()
        container.dominantColorExtractor.clearCache()
        await refreshUsage()
    }

    private func clearArtworkCache() async {
        guard let container else { return }
        isClearingArtwork = true
        defer { isClearingArtwork = false }
        await container.artworkImageCache.clearAllCovers()
        container.dominantColorExtractor.clearCache()
        artworkCleared = true
    }
}

// MARK: - Downloads section

/// Корзина строки загрузок: удаляет только после вопроса.
private struct RemoveDownloadButton: View {
    let question: LocalizedStringKey
    let remove: () async -> Void
    @State private var isAsking = false

    var body: some View {
        Button(role: .destructive) { isAsking = true } label: {
            Image(systemName: "trash")
                .foregroundStyle(.red)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Remove Download")
        .confirmationDialog(question, isPresented: $isAsking, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { Task { await remove() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The audio files will be deleted from this device.")
        }
    }
}

struct DownloadsSectionView: View {
    @Environment(\.appContainer) private var container
    @State private var isAskingToClearAll = false
    let vm: DownloadsViewModel

    private var cacheSettings: CacheSettings? { container?.cacheSettings }

    var body: some View {
        Section {
            LabeledContent {
                Text(vm.usedBytesFormatted)
                    .foregroundStyle(.secondary)
            } label: {
                Label {
                    Text("Used")
                } icon: {
                    SettingsIcon(systemImage: "arrow.down.circle.fill")
                }
            }

            if let cacheSettings {
                Picker(selection: Binding<DownloadFormat>(
                    get: { cacheSettings.downloadFormat },
                    set: { newValue in cacheSettings.downloadFormat = newValue }
                )) {
                    ForEach(DownloadFormat.allCases) { format in
                        Text(format.displayName).tag(format)
                    }
                } label: {
                    Label {
                        Text("Format")
                    } icon: {
                        SettingsIcon(systemImage: "waveform")
                    }
                }
                .pickerStyle(.menu)
            }

            if let keeper = container?.favoritesKeeper {
                FavoritesKeepToggle(keeper: keeper)
            }

            if !vm.displayAlbums.isEmpty {
                DisclosureGroup {
                    ForEach(vm.displayAlbums) { album in
                        HStack(spacing: CassetteSpacing.m) {
                            CoverArtCard(id: album.coverArtId ?? album.albumId, size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(album.name)
                                    .font(.subheadline)
                                    .lineLimit(1)
                                if let total = album.totalTracksCount {
                                    Text("\(album.downloadedTracksCount)/\(total) tracks")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                } else {
                                    Text("\(album.downloadedTracksCount) tracks")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            RemoveDownloadButton(question: "Remove downloaded album?") { await vm.removeAlbum(album) }
                        }
                    }
                } label: {
                    Label {
                        Text("Albums (\(vm.displayAlbums.count))")
                    } icon: {
                        SettingsIcon(systemImage: "music.note.list")
                    }
                }
            }

            if !vm.downloadedPlaylists.isEmpty {
                DisclosureGroup {
                    ForEach(vm.downloadedPlaylists) { playlist in
                        HStack(spacing: CassetteSpacing.m) {
                            CoverArtCard(id: playlist.playlistId, size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(PlaylistDisplayName.of(playlist.name))
                                    .font(.subheadline)
                                    .lineLimit(1)
                                Text("\(playlist.tracksCount)/\(playlist.totalTracksCount) tracks")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            RemoveDownloadButton(question: "Remove downloaded playlist?") { await vm.removePlaylist(playlist) }
                        }
                    }
                } label: {
                    Label {
                        Text("Playlists (\(vm.downloadedPlaylists.count))")
                    } icon: {
                        SettingsIcon(systemImage: "list.bullet")
                    }
                }
            }

            if vm.displayAlbums.isEmpty && vm.downloadedPlaylists.isEmpty {
                Text("No downloaded content.")
                    .foregroundStyle(.secondary)
                    .font(.footnote)
            }

        } header: {
            Text("Downloads")
        } footer: {
            Text("Downloaded tracks are stored permanently and available offline. Format sets the quality new downloads are fetched at.")
        }

        if vm.isClearingAll || !vm.displayAlbums.isEmpty || !vm.downloadedPlaylists.isEmpty {
            Section {
                SettingsDestructiveButton(title: "Clear all downloads", isWorking: vm.isClearingAll) {
                    isAskingToClearAll = true
                }
                .confirmationDialog(
                    "Удалить все загрузки?",
                    isPresented: $isAskingToClearAll,
                    titleVisibility: .visible
                ) {
                    Button("Удалить", role: .destructive) {
                        Task { await vm.clearAll() }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    if container?.favoritesKeeper.isEnabled == true {
                        Text("Без интернета эти песни играть не будут. На сервере всё останется. Любимое скачается снова: включено «Держать Любимое в телефоне».")
                    } else {
                        Text("Без интернета эти песни играть не будут. На сервере всё останется.")
                    }
                }
            }
        }
    }
}
