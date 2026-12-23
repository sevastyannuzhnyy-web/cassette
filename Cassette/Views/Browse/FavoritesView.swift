// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI
import SwiftData
import SwiftSonic
import OSLog

struct FavoritesView: View {
    @Environment(\.appContainer) private var container
    @State private var viewModel: FavoritesViewModel?
    @State private var songToAddToPlaylist: DisplayableSong?
    @State private var showDownloadWarning = false
    @State private var searchText = ""
    /// Count quoted by the warning — captured at tap time so the dialog can't show a stale number.
    @State private var downloadWarningCount = 0

    var body: some View {
        Group {
            if let vm = viewModel {
                content(vm)
            } else {
                LoadingStateView()
            }
        }
        .cassetteContentWidth()
        .navigationTitle("Favorites")
        .onAppear {
            guard let container else { return }
            if viewModel == nil {
                viewModel = FavoritesViewModel(
                    libraryService: container.libraryService,
                    downloadService: container.downloadService,
                    toastService: container.toastService,
                    serverState: container.serverState,
                    modelContainer: container.modelContainer
                )
            }
        }
        .task(id: container?.serverState.libraryLoadKey) { await viewModel?.load() }
        // Звезда снята или поставлена где угодно: строка уходит или появляется сразу.
        .onReceive(NotificationCenter.default.publisher(for: .cassetteFavoriteDidChange)) { _ in
            Task { await viewModel?.load() }
        }
    }

    @ViewBuilder
    private func content(_ vm: FavoritesViewModel) -> some View {
        let isEmpty = vm.isEmpty
        if vm.isLoading && isEmpty {
            LoadingStateView()
        } else if let error = vm.error, isEmpty {
            EmptyStateView(error: error, offersDownloads: true) { Task { await vm.load() } }
        } else if isEmpty {
            EmptyStateView(systemImage: "star", title: "No favorites yet")
        } else {
            let search = ListSearch(searchText)
            let songs = vm.displaySongs
            let rows = search.rows(songs)
            let albums = vm.isOffline ? [] : vm.albums.filter { search.matches($0.name, $0.artist) }
            let artists = vm.isOffline ? [] : vm.artists.filter { search.matches($0.name) }
            List {
                #if os(macOS)
                ListSearchField(text: $searchText, prompt: "Найти в Любимом")
                    .listRowSeparator(.hidden)
                #endif
                // Одни песни: экран и так «Любимое».
                songsSection(vm, songs, shown: rows, showsTitle: !(albums.isEmpty && artists.isEmpty))
                albumsSection(albums)
                artistsSection(artists)
                if rows.isEmpty, albums.isEmpty, artists.isEmpty { NothingFoundRow() }
            }
            .listStyle(.plain)
            .listSearch($searchText, prompt: "Найти в Любимом")
            .miniPlayerBottomMargin()
            .refreshable { await vm.load() }
            .sheet(item: $songToAddToPlaylist) { song in
                AddToPlaylistSheet(song: song)
            }
            .bulkDownloadConfirmation(trackCount: downloadWarningCount, isPresented: $showDownloadWarning) {
                Task { await vm.downloadAll() }
            }
        }
    }

    @ViewBuilder
    private func songsSection(
        _ vm: FavoritesViewModel, _ songs: [DisplayableSong],
        shown rows: [(offset: Int, element: DisplayableSong)], showsTitle: Bool
    ) -> some View {
        if !rows.isEmpty {
            let found = rows.map(\.element)
            Section {
                // Shuffle / Play / Download, sized exactly as the album and playlist headers:
                // 44pt Liquid Glass circles either side of the accent Play capsule. Those views
                // colour their glyphs from the cover's dominant colour; this list has no cover,
                // so the glyph is `.primary` and Play keeps its own accent defaults.
                HStack(spacing: CassetteSpacing.m) {
                    Button {
                        HapticFeedback.medium.trigger()
                        Task { await container?.playShuffled(found) }
                    } label: {
                        Image(systemName: "shuffle")
                            .font(.cassetteCellTitle)
                            .foregroundStyle(.primary)
                            .cassetteGlassButton(size: 44)
                    }
                    .accessibilityLabel("Shuffle")

                    PlayButton(action: {
                        Task { await container?.play(found) }
                    }, isDisabled: vm.isDownloadingAll)
                    .frame(maxWidth: 220)

                    // Скачивает всё Любимое, а не найденное.
                    if !vm.isOffline, found.count == songs.count { downloadAllButton(vm, totalCount: songs.count) }
                }
                .buttonStyle(.borderless)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .padding(.vertical, 4)

                // Both sub-views below drive a @Query keyed on the server id, so neither is shown
                // until the active server is known.
                if vm.isDownloadingAll, let serverId = container?.serverState.activeServer?.id {
                    DownloadProgressView(
                        songs: songs,
                        total: songs.count,
                        serverId: serverId,
                        secondaryColor: .secondary
                    )
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }

                if let serverId = container?.serverState.activeServer?.id {
                    FavoriteSongRows(
                        rows: rows,
                        serverId: serverId,
                        downloadingIds: vm.downloadingIds,
                        onTap: { index in
                            Task {
                                await container?.play(songs, at: index)
                            }
                        },
                        onDownload: { id in Task { await vm.downloadSong(id: id) } },
                        onRemoveDownload: { id in Task { await vm.removeDownload(id: id) } },
                        onAddToPlaylist: { songToAddToPlaylist = $0 }
                    )
                }
            } header: {
                if showsTitle { Text("Songs") }
            }
        }
    }

    /// Icon-only "download every favorite song", styled like the album/playlist download button:
    /// 44pt glass, `arrow.down.circle` when nothing is local and `.dotted` once some of the list
    /// is. Starred songs only — favorited albums and artists are untouched. Those views offer a
    /// third, destructive state (a trash button wiping the album's downloads); that is not the
    /// same affordance here, so a fully-downloaded list simply disables the button.
    /// Icon-only means the accessibility label is all VoiceOver has to go on.
    private func downloadAllButton(_ vm: FavoritesViewModel, totalCount: Int) -> some View {
        Button {
            Task {
                // Re-count against disk on tap: the warning must quote what will actually be
                // fetched, not a number cached at load time.
                let remaining = await vm.refreshPendingDownloadCount()
                guard remaining > 0 else { return }
                if remaining > BulkDownload.confirmationThreshold {
                    downloadWarningCount = remaining
                    showDownloadWarning = true
                } else {
                    await vm.downloadAll()
                }
            }
        } label: {
            Image(systemName: vm.pendingDownloadCount < totalCount
                  ? "arrow.down.circle.dotted"
                  : "arrow.down.circle")
                .font(.cassetteCellTitle)
                .foregroundStyle(.primary)
                // Swapped for a spinner in place, so the row doesn't resize mid-batch.
                .opacity(vm.isDownloadingAll ? 0 : 1)
                .overlay { if vm.isDownloadingAll { ProgressView().controlSize(.small) } }
                .cassetteGlassButton(size: 44)
        }
        .disabled(vm.pendingDownloadCount == 0 || vm.isDownloadingAll)
        .accessibilityLabel(vm.isDownloadingAll
            ? Text("Downloading all favorite songs")
            : Text("Download all favorite songs"))
    }

    @ViewBuilder
    private func albumsSection(_ albums: [AlbumID3]) -> some View {
        if !albums.isEmpty {
            Section("Albums") {
                ForEach(albums) { album in
                    NavigationLink(value: HomeDestination.album(album)) {
                        AlbumRow(
                            albumId: album.id,
                            name: album.name,
                            artist: album.artist,
                            year: album.year,
                            coverArtId: album.coverArt
                        )
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func artistsSection(_ artists: [ArtistID3]) -> some View {
        if !artists.isEmpty {
            Section("Artists") {
                ForEach(artists) { artist in
                    NavigationLink(value: HomeDestination.artist(artist)) {
                        ArtistRow(artist: artist)
                    }
                }
            }
        }
    }
}

// MARK: - Live download indicator rows

/// The favourites' song rows, split out so a single `@Query` on `DownloadedTrack` drives every
/// row's downloaded state live — the same mechanism the album and playlist detail views use,
/// filtered by server since a favourites list has no album or playlist id to key on.
private struct FavoriteSongRows: View {
    let rows: [(offset: Int, element: DisplayableSong)]
    let downloadingIds: Set<String>
    let onTap: (Int) -> Void
    let onDownload: (String) -> Void
    let onRemoveDownload: (String) -> Void
    let onAddToPlaylist: (DisplayableSong) -> Void

    @Query private var downloadedTracks: [DownloadedTrack]

    init(
        rows: [(offset: Int, element: DisplayableSong)],
        serverId: UUID,
        downloadingIds: Set<String>,
        onTap: @escaping (Int) -> Void,
        onDownload: @escaping (String) -> Void,
        onRemoveDownload: @escaping (String) -> Void,
        onAddToPlaylist: @escaping (DisplayableSong) -> Void
    ) {
        self.rows = rows
        self.downloadingIds = downloadingIds
        self.onTap = onTap
        self.onDownload = onDownload
        self.onRemoveDownload = onRemoveDownload
        self.onAddToPlaylist = onAddToPlaylist
        let sid = serverId
        _downloadedTracks = Query(filter: #Predicate<DownloadedTrack> { $0.serverId == sid })
    }

    var body: some View {
        // Built once per body evaluation rather than inside the row closure.
        let downloadedSongIds = Set(downloadedTracks.map(\.songId))
        ForEach(rows, id: \.element.id) { index, song in
            let liveDownloaded = downloadedSongIds.contains(song.id)
            let isDownloading = downloadingIds.contains(song.id)
            SongRow(
                song: song.withDownloaded(liveDownloaded),
                index: index + 1,
                showCoverArt: true,
                isFavorite: true,
                onDownload: (liveDownloaded || isDownloading) ? nil : { onDownload(song.id) },
                onRemoveDownload: liveDownloaded ? { onRemoveDownload(song.id) } : nil,
                isDownloading: isDownloading,
                onAddToPlaylist: onAddToPlaylist
            )
            .contentShape(Rectangle())
            .onTapGesture { onTap(index) }
            .songSwipeActions(
                song: song.withDownloaded(liveDownloaded),
                onDownload: (liveDownloaded || isDownloading) ? nil : { onDownload(song.id) }
            )
        }
    }
}
