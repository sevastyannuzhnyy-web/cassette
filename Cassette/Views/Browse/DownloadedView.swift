// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI
import SwiftData

struct DownloadedView: View {
    @Environment(\.appContainer) private var container

    var body: some View {
        Group {
            if let serverId = container?.serverState.activeServer?.id {
                DownloadedContent(serverId: serverId, keeper: container?.favoritesKeeper)
            } else {
                EmptyStateView(
                    systemImage: "arrow.down.circle",
                    title: "No Server",
                    subtitle: "Connect to a server to manage downloads."
                )
            }
        }
        .cassetteContentWidth()
        .navigationTitle("Downloads")
    }
}

// MARK: - Content

private struct DownloadedContent: View {
    let serverId: UUID
    let keeper: FavoritesKeeper?
    @Query private var albums: [DownloadedAlbum]
    @Query private var playlists: [DownloadedPlaylist]
    @Query private var tracks: [DownloadedTrack]
    @State private var isShowingStorage = false
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #endif

    init(serverId: UUID, keeper: FavoritesKeeper?) {
        self.serverId = serverId
        self.keeper = keeper
        let sid = serverId
        _albums = Query(
            filter: #Predicate<DownloadedAlbum> { album in album.serverId == sid },
            sort: [SortDescriptor(\DownloadedAlbum.name)]
        )
        _playlists = Query(
            filter: #Predicate<DownloadedPlaylist> { playlist in playlist.serverId == sid },
            sort: [SortDescriptor(\DownloadedPlaylist.name)]
        )
        _tracks = Query(filter: #Predicate<DownloadedTrack> { track in track.serverId == sid })
    }

    /// Песни, скачанные ради Любимого, живут в строке «Любимое», а не сотней неполных альбомов.
    /// Песни альбомов, скачанных целиком, остаются в счёте своего альбома.
    private var displayAlbums: [DownloadedAlbumDisplay] {
        let owned = keeper?.ownedIds ?? []
        guard !owned.isEmpty else { return DownloadedAlbumMerger.merge(records: albums, tracks: tracks) }
        let fullAlbumIds = Set(albums.map(\.albumId))
        let shown = tracks.filter { !owned.contains($0.songId) || $0.albumId.map(fullAlbumIds.contains) == true }
        return DownloadedAlbumMerger.merge(records: albums, tracks: shown)
    }

    private var isEmpty: Bool { displayAlbums.isEmpty && playlists.isEmpty }

    var body: some View {
        Group {
            #if os(macOS)
            downloadedListMacOS
            #else
            downloadedListiOS
            #endif
        }
        // Открыл «Загрузки» — недокачанное Любимое пробует ещё раз.
        .task {
            await keeper?.refreshCounts()
            keeper?.requestSync()
        }
        #if os(iOS)
        .navigationDestination(isPresented: $isShowingStorage) { SettingsView() }
        #endif
    }

    /// «Освободить»: туда, где место освобождается (загрузки и кэш в Настройках); само ничего не удаляет.
    private func openStorage() {
        #if os(macOS)
        MacOSSettingsView.selectStorageTab()
        openSettings()
        #else
        isShowingStorage = true
        #endif
    }

    /// Переключатель Любимого и, когда оно включено, его строка; дальше пустое состояние, если больше ничего нет.
    @ViewBuilder
    private var favoritesSection: some View {
        if let keeper {
            Section {
                FavoritesKeepToggle(keeper: keeper)
                if keeper.isEnabled {
                    FavoritesKeepProgressRow(keeper: keeper)
                    if case .outOfSpace = keeper.status {
                        Button("Освободить", action: openStorage)
                    }
                }
            }
            if isEmpty && !keeper.isEnabled {
                emptyState
            }
        } else if isEmpty {
            emptyState
        }
    }

    private var emptyState: some View {
        Section {
            EmptyStateView(
                systemImage: "arrow.down.circle",
                title: "Nothing downloaded",
                subtitle: "Albums and playlists you download will be available here, even offline."
            )
            .padding(.vertical, CassetteSpacing.xxl)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
        }
    }

    #if os(macOS)
    private var downloadedListMacOS: some View {
        ScrollViewReader { proxy in
            List {
                favoritesSection

                if !displayAlbums.isEmpty {
                    Section("Albums") {
                        ForEach(displayAlbums) { display in
                            NavigationLink(value: HomeDestination.downloadedAlbum(display)) {
                                HStack(spacing: CassetteSpacing.m) {
                                    CoverArtCard(id: display.coverArtId ?? display.albumId, size: 56)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(display.name)
                                            .font(.cassetteCellTitle)
                                            .lineLimit(1)
                                        if let artist = display.artist {
                                            Text(artist)
                                                .font(.cassetteCellSubtitle)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        Text("\(display.downloadedTracksCount) tracks")
                                            .font(.cassetteCaption)
                                            .foregroundStyle(.tertiary)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.vertical, CassetteSpacing.xs)
                            }
                            .id(display.id)
                        }
                    }
                }

                if !playlists.isEmpty {
                    Section("Playlists") {
                        ForEach(playlists) { playlist in
                            NavigationLink(value: HomeDestination.playlistById(id: playlist.playlistId, name: playlist.name, coverArtId: playlist.coverArtId, hasZoomSource: false)) {
                                HStack(spacing: CassetteSpacing.m) {
                                    CoverArtCard(id: playlist.coverArtId ?? playlist.playlistId, size: 56)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(PlaylistDisplayName.of(playlist.name))
                                            .font(.cassetteCellTitle)
                                            .lineLimit(1)
                                        Text("\(playlist.tracksCount) tracks\(playlist.isComplete ? "" : " (не полностью)")")
                                            .font(.cassetteCaption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.vertical, CassetteSpacing.xs)
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
        }
    }
    #endif

    private var downloadedListiOS: some View {
        ScrollViewReader { proxy in
            List {
                favoritesSection

                if !displayAlbums.isEmpty {
                    Section("Albums") {
                        ForEach(displayAlbums) { display in
                            NavigationLink(value: HomeDestination.downloadedAlbum(display)) {
                                HStack(spacing: CassetteSpacing.m) {
                                    CoverArtCard(id: display.coverArtId ?? display.albumId, size: 56)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(display.name)
                                            .font(.cassetteCellTitle)
                                            .lineLimit(1)
                                        if let artist = display.artist {
                                            Text(artist)
                                                .font(.cassetteCellSubtitle)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        Text("\(display.downloadedTracksCount) tracks")
                                            .font(.cassetteCaption)
                                            .foregroundStyle(.tertiary)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.vertical, CassetteSpacing.xs)
                            }
                            .id(display.id)
                        }
                    }
                }

                if !playlists.isEmpty {
                    Section("Playlists") {
                        ForEach(playlists) { playlist in
                            NavigationLink(value: HomeDestination.playlistById(id: playlist.playlistId, name: playlist.name, coverArtId: playlist.coverArtId, hasZoomSource: false)) {
                                HStack(spacing: CassetteSpacing.m) {
                                    CoverArtCard(id: playlist.coverArtId ?? playlist.playlistId, size: 56)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(PlaylistDisplayName.of(playlist.name))
                                            .font(.cassetteCellTitle)
                                            .lineLimit(1)
                                        Text("\(playlist.tracksCount) tracks\(playlist.isComplete ? "" : " (не полностью)")")
                                            .font(.cassetteCaption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.vertical, CassetteSpacing.xs)
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .miniPlayerBottomMargin()
            .safeAreaInset(edge: .trailing, spacing: 0) {
                if displayAlbums.count >= 20 {
                    AlphabetJumpBar(
                        availableLetters: displayAlbums.availableAlphabetLetters(keyPath: \.name),
                        onLetterTap: { letter in
                            if let id = firstAlphabetItemID(forLetter: letter, in: displayAlbums, keyPath: \.name) {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    proxy.scrollTo(id, anchor: .top)
                                }
                            }
                        }
                    )
                    .padding(.trailing, 4)
                }
            }
        }
    }
}
