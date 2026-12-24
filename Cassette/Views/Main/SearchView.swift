// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI
import SwiftSonic
import SwiftData
import OSLog

// MARK: - WARNING — DO NOT add @Observable / @Query / @Bindable observations to SearchView's body
//
// SearchView owns the .navigationDestination modifiers for the entire search tab.
// Any @Observable, @Query, or @Bindable observation read in this view's body
// (including inside destination closures) will cause SearchView to re-render
// whenever that observed value mutates — for example when destinations load
// artwork or when SearchHistoryService writes to the SwiftData container.
//
// Each re-render re-evaluates all .navigationDestination closures. If SwiftUI
// treats the resulting struct change as a view identity change it discards the
// existing pushed view and inserts a new one, producing a visual layering bug
// where the wrong view appears on top during the push animation.
//
// This bug has regressed FIVE times. Do not introduce a sixth.
//
// AUDIT (2026-05-27) — SearchHistoryListView @Query cascade: confirmed root cause.
//
// SearchHistoryListView owns @Query<SearchHistoryEntry>. SwiftData's @Query
// re-evaluates whenever mainContext (modelContainer.mainContext) saves, regardless
// of which entity type changed. Two confirmed background drivers:
//
//   Driver 1 — PinService.modelContext IS mainContext. Every pin/unpin anywhere
//   in the app saves mainContext → @Query re-evaluates → SwiftData re-applies
//   all SearchHistoryEntry property values from store through @Model's @Observable
//   setters → coverArtId/serverId fire as "changed" for EVERY in-memory entry.
//
//   Driver 2 — PlaybackSessionService.savePosition() fires every 5 s during
//   playback on an actor-isolated background context. SwiftData auto-merges that
//   save into mainContext → same cascade as Driver 1.
//
// Additionally, SearchHistoryService.record() for a NEW entry merges the insert
// into mainContext, setting all @Model properties via their setters for the first
// time → observation fires once per new history entry (user-triggered).
//
// Fix direction (not applied here): isolate SearchHistoryListView from mainContext
// saves by moving it to a dedicated background context (see planned fix).
//
// Regression 1 — historyEntries @Query in SearchView body
//   Fix: extract into SearchHistoryListView child view (Option C).
// Regression 2 — artworkImageCache @Observable read in destination closures
//   Fix: AlbumDetailView reads its own @Environment(ArtworkImageCache.self).
// Regression 3 — allFavorites @Query in SearchView body
//   Fix: extract into SearchSongResultsSection child view.
// Regression 4 — @Model SearchHistoryEntry held as .navigationDestination(item:) binding
//   SwiftData @Model uses ObjectIdentifier-based Hashable; a concurrent
//   SearchHistoryService write refreshes the managed object and can invalidate the
//   reference, causing SwiftUI to treat the item as new and re-instantiate the
//   destination. Fix: SearchHistoryNavTarget (plain value struct).
// Regression 5 — .navigationDestination(item:) used for a destination that itself
//   pushes further views. The binding-based modifier is re-evaluated by iOS during
//   nested pushes, destroying and re-instantiating the source destination view even
//   when the binding item is a stable value type. Fix: always use
//   .navigationDestination(for: Type.self) backed by NavigationPath for any
//   destination that is part of a multi-level flow.
//
// The safe pattern:
// - Observations needed only for search results UI → put them in a child view.
// - Values needed by destination views → have the destination read them from
//   its own @Environment, not from a parameter passed through this body.
// - Navigation binding items → use plain value types (struct / enum), never @Model.
// - Any destination that can push further → use .navigationDestination(for:) +
//   NavigationPath, never .navigationDestination(item:).

/// Value-type snapshot of a SearchHistoryEntry used as the navigation binding item.
/// Using a plain struct (stable Hashable) avoids the ObjectIdentifier instability of
/// holding a @Model reference in .navigationDestination(item:) — see guard comment above.
struct SearchHistoryNavTarget: Hashable {
    let itemId: String
    let itemType: String
    let displayName: String
    let coverArtId: String?
}

struct SearchView: View {
    @Binding var searchQuery: String
    @Binding var path: NavigationPath
    @Environment(\.appContainer) private var container
    @State private var viewModel: SearchViewModel?
    #if !MOOZIG_STORE
    @State private var fetchModel: SongFetchModel?
    #endif
    @State private var songToAddToPlaylist: DisplayableSong?
    @State private var connectionChanges = 0

    init(searchQuery: Binding<String>, path: Binding<NavigationPath>) {
        self._searchQuery = searchQuery
        self._path = path
    }

    private var serverId: String {
        container?.serverState.activeServer?.id.uuidString ?? ""
    }

    var body: some View {
        let _ = Self._printChanges()
        // [DIAG] Measures how often and how quickly body is re-evaluated on search open.
        let _ = Logger.ui.debug("[SEARCH-OPEN] SearchView.body — query='\(searchQuery, privacy: .public)'")
        let trimmed = searchQuery.trimmingCharacters(in: .whitespaces)
        Group {
            if trimmed.isEmpty {
                SearchHistoryListView(
                    serverId: serverId,
                    path: $path
                )
            } else {
                List {
                    if let vm = viewModel {
                        activeSearchContent(vm)
                    }
                }
                .listStyle(.plain)
                .miniPlayerBottomMargin()
            }
        }
        .navigationDestination(for: ArtistID3.self) { artist in
            HistoryRecordingView {
                await container?.searchHistoryService.record(
                    itemId: artist.id, itemType: "artist",
                    displayName: artist.name, coverArtId: artist.coverArt,
                    serverId: serverId
                )
            } content: {
                #if os(macOS)
                ArtistDetailMacOS(artistId: artist.id, artistName: artist.name, coverArtId: artist.coverArt)
                #else
                ArtistDetailView(artist: artist)
                #endif
            }
        }
        .navigationDestination(for: AlbumID3.self) { album in
            HistoryRecordingView {
                await container?.searchHistoryService.record(
                    itemId: album.id, itemType: "album",
                    displayName: album.name, coverArtId: album.coverArt,
                    serverId: serverId
                )
            } content: {
                #if os(macOS)
                AlbumDetailMacOS(albumId: album.id, albumName: album.name, coverArtId: album.coverArt)
                #else
                AlbumDetailView(album: album)
                #endif
            }
        }
        .navigationDestination(for: HomeDestination.self) { destination in
            switch destination {
            case .album(let album):
                #if os(macOS)
                AlbumDetailMacOS(albumId: album.id, albumName: album.name, coverArtId: album.coverArt)
                #else
                AlbumDetailView(album: album, coverArtId: album.coverArt)
                #endif
            case .albumById(let id, let name, _, let coverArtId, _):
                #if os(macOS)
                AlbumDetailMacOS(albumId: id, albumName: name, coverArtId: coverArtId)
                #else
                AlbumDetailView(albumId: id, albumName: name, coverArtId: coverArtId)
                #endif
            case .artist(let artist):
                #if os(macOS)
                ArtistDetailMacOS(artistId: artist.id, artistName: artist.name, coverArtId: artist.coverArt)
                #else
                ArtistDetailView(artist: artist)
                #endif
            case .artistById(let id, let name, let coverArtId):
                #if os(macOS)
                ArtistDetailMacOS(artistId: id, artistName: name, coverArtId: coverArtId)
                #else
                ArtistDetailView(artistId: id, artistName: name, coverArtId: coverArtId)
                #endif
            case .artistBestOf(let id, let name, let coverArtId):
                ArtistBestOfView(artistId: id, artistName: name, coverArtId: coverArtId)
            #if os(macOS)
            case .playlist(let playlist):
                PlaylistDetailMacOS(playlistId: playlist.id, name: playlist.name, coverArtId: playlist.coverArt)
            #endif
            default:
                // «К плейлисту» из плеера ложится и в стек поиска.
                #if os(iOS)
                HomeDestinationView(destination: destination)
                #else
                EmptyView()
                #endif
            }
        }
        .navigationDestination(for: SearchMoreTarget.self) { target in
            SearchMoreView(target: target)
        }
        .navigationDestination(for: SearchHistoryNavTarget.self) { entry in
            switch entry.itemType {
            case "artist":
                #if os(macOS)
                ArtistDetailMacOS(artistId: entry.itemId, artistName: entry.displayName, coverArtId: entry.coverArtId)
                #else
                ArtistDetailView(artistId: entry.itemId, artistName: entry.displayName, coverArtId: entry.coverArtId)
                #endif
            default:
                #if os(macOS)
                AlbumDetailMacOS(albumId: entry.itemId, albumName: entry.displayName, coverArtId: entry.coverArtId)
                #else
                AlbumDetailView(albumId: entry.itemId, albumName: entry.displayName, coverArtId: entry.coverArtId)
                #endif
            }
        }
        .onAppear {
            // [DIAG] Time the onAppear block (viewModel init is the only work here).
            let t0 = Date()
            Logger.ui.debug("[SEARCH-OPEN] SearchView.onAppear start")
            guard let svc = container?.libraryService else {
                Logger.ui.debug("[SEARCH-OPEN] SearchView.onAppear — no libraryService, early return")
                return
            }
            let wasNil = viewModel == nil
            if viewModel == nil, let state = container?.serverState {
                viewModel = SearchViewModel(libraryService: svc, serverState: state)
            }
            #if !MOOZIG_STORE
            if fetchModel == nil, let container {
                fetchModel = Self.makeFetchModel(container)
            }
            #endif
            Logger.ui.debug("[SEARCH-OPEN] SearchView.onAppear done — \(Int(Date().timeIntervalSince(t0) * 1000))ms — viewModel \(wasNil ? "created" : "already existed", privacy: .public)")
        }
        // Сеть слушает дочерний вью: наблюдение isOnline прямо в этом body ломало навигацию.
        .background { ConnectionProbe { connectionChanges += 1 } }
        .task(id: SearchScopeKey(query: searchQuery, musicFolderId: container?.serverState.activeServer?.selectedMusicFolderId,
                                 connectionChanges: connectionChanges)) {
            // [DIAG] Fires on every searchQuery change including the initial empty-string open.
            // search("") synchronously sets searchResults = nil on MainActor, which can
            // trigger a SwiftUI re-render while the search bar animation is in flight.
            let t0 = Date()
            Logger.ui.debug("[SEARCH-OPEN] task(id:searchQuery) fired — query='\(searchQuery, privacy: .public)'")
            #if MOOZIG_STORE
            await viewModel?.search(query: searchQuery)
            #else
            async let catalog: Void = fetchModel?.search(query: searchQuery) ?? ()
            await viewModel?.search(query: searchQuery)
            await catalog
            #endif
            Logger.ui.debug("[SEARCH-OPEN] task(id:searchQuery) done — \(Int(Date().timeIntervalSince(t0) * 1000))ms")
        }
        .sheet(item: $songToAddToPlaylist) { song in
            AddToPlaylistSheet(song: song)
        }
        .cassetteContentWidth()
    }

    // MARK: - Active search state

    @ViewBuilder
    private func activeSearchContent(_ vm: SearchViewModel) -> some View {
        switch vm.display {
        case .offline:
            LocalSearchResultsSection(
                query: searchQuery.trimmingCharacters(in: .whitespaces),
                onAddToPlaylist: { s in songToAddToPlaylist = s }
            )
        case .loading:
            HStack {
                Spacer()
                ProgressView()
                Spacer()
            }
            .listRowSeparator(.hidden)
            .padding(.vertical, CassetteSpacing.xl)
        case .failed:
            if let error = vm.searchError {
                EmptyStateView(error: error) { Task { await vm.search(query: searchQuery) } }
                .listRowSeparator(.hidden)
                // The server is unreachable while the device still has a path (server down, off-VPN):
                // downloads are the only thing we can still answer with.
                LocalSearchResultsSection(
                    query: searchQuery.trimmingCharacters(in: .whitespaces),
                    showsEmptyState: false,
                    onAddToPlaylist: { s in songToAddToPlaylist = s }
                )
            }
        case .results(let refreshing):
            if let layout = vm.layout {
                resultsContent(layout, vm: vm, refreshing: refreshing)
            }
        case .empty:
            catalogSection(libraryEmpty: true, hiddenSongIds: [])
        case .idle:
            EmptyView()
        }
    }

    @ViewBuilder
    private func catalogSection(libraryEmpty: Bool, hiddenSongIds: Set<String>) -> some View {
        #if MOOZIG_STORE
        if libraryEmpty {
            EmptyStateView(systemImage: "magnifyingglass", title: "Ничего не нашлось")
                .listRowSeparator(.hidden)
        }
        #else
        if let fetchModel {
            CatalogSearchSection(model: fetchModel, libraryEmpty: libraryEmpty, hiddenSongIds: hiddenSongIds)
        }
        #endif
    }

    #if !MOOZIG_STORE
    /// Песня, что уже была в библиотеке, играет как тап в результатах библиотеки: волна дальше идёт от неё.
    /// Скачанную волна ещё не знает (/seed ответил бы 400): она встаёт следующей, повторный тап играет её одну.
    private static func makeFetchModel(_ container: AppContainer) -> SongFetchModel {
        let server = container.serverService
        return SongFetchModel(
            client: SongFetchClient(endpoint: { try await WaveEndpoint.live(server: server) }),
            isOnline: { container.serverState.isOnline },
            play: { song, inLibrary in
                if inLibrary {
                    await container.waveModel.play(song: song)
                    return
                }
                await container.play([song])
            },
            arrived: { await container.playFetched($0) },
            showError: { container.toastService.showError($0) }
        )
    }
    #endif

    /// While a newer query is in flight the previous results stay in place, dimmed, with a small
    /// spinner in the first title row: the list never blanks out between keystrokes.
    @ViewBuilder
    private func resultsContent(_ layout: SearchLayout, vm: SearchViewModel, refreshing: Bool) -> some View {
        bestMatchSection(
            layout.best,
            refreshing: refreshing,
            spinner: refreshing && layout.songs.isEmpty && layout.albums.isEmpty && layout.artists.isEmpty
        )
        SearchSongResultsSection(
            songs: layout.topSongs.map { DisplayableSong(from: $0) },
            onAddToPlaylist: { s in songToAddToPlaylist = s },
            playsWave: true,
            dimmed: refreshing,
            spinner: refreshing,
            more: layout.hasMoreSongs ? SearchMoreTarget(query: vm.resultsQuery, kind: .songs) : nil
        )
        albumResultsSection(
            layout.topAlbums,
            refreshing: refreshing,
            spinner: refreshing && layout.songs.isEmpty,
            more: layout.hasMoreAlbums ? SearchMoreTarget(query: vm.resultsQuery, kind: .albums) : nil
        )
        artistResultsSection(
            layout.artists,
            refreshing: refreshing,
            spinner: refreshing && layout.songs.isEmpty && layout.albums.isEmpty
        )
        playlistResultsSection(layout.playlists, vm: vm, refreshing: refreshing)
        catalogSection(libraryEmpty: false, hiddenSongIds: Set((vm.searchResults?.song ?? []).map(\.id)))
    }

    /// No title: being first and alone says it.
    @ViewBuilder
    private func bestMatchSection(_ best: SearchLayout.Best?, refreshing: Bool, spinner: Bool) -> some View {
        switch best {
        case .artist(let artist):
            SearchResultsSection(nil, dimmed: refreshing, spinner: spinner) {
                NavigationLink(value: artist) { ArtistRow(artist: artist) }
            }
        case .album(let album):
            SearchResultsSection(nil, dimmed: refreshing, spinner: spinner) {
                SearchAlbumLink(album: album)
            }
        case .song(let song):
            SearchSongResultsSection(
                title: nil,
                songs: [DisplayableSong(from: song)],
                onAddToPlaylist: { s in songToAddToPlaylist = s },
                playsWave: true,
                dimmed: refreshing,
                spinner: spinner
            )
        case nil:
            EmptyView()
        }
    }

    @ViewBuilder
    private func artistResultsSection(_ artists: [ArtistID3], refreshing: Bool, spinner: Bool) -> some View {
        if !artists.isEmpty {
            SearchResultsSection("Artists", dimmed: refreshing, spinner: spinner) {
                ForEach(artists) { artist in
                    NavigationLink(value: artist) {
                        ArtistRow(artist: artist)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func albumResultsSection(_ albums: [AlbumID3], refreshing: Bool, spinner: Bool, more: SearchMoreTarget?) -> some View {
        if !albums.isEmpty {
            SearchResultsSection("Albums", dimmed: refreshing, spinner: spinner) {
                ForEach(albums) { album in
                    SearchAlbumLink(album: album)
                }
                if let more { SearchMoreLink(target: more) }
            }
        }
    }

    @ViewBuilder
    private func playlistResultsSection(_ playlists: [Playlist], vm: SearchViewModel, refreshing: Bool) -> some View {
        if !playlists.isEmpty {
            SearchResultsSection("Playlists", dimmed: refreshing) {
                ForEach(playlists) { playlist in
                    PinnableLink(value: HomeDestination.playlist(playlist)) {
                        OnlinePlaylistRow(playlist: playlist, onActionCompleted: { vm.loadPlaylists() })
                    }
                }
            }
        }
    }

    private struct SearchAlbumLink: View {
        let album: AlbumID3

        var body: some View {
            PinnableLink(value: album) {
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

    private struct SearchMoreLink: View {
        let target: SearchMoreTarget

        var body: some View {
            NavigationLink(value: target) {
                Text(target.kind == .songs ? "Все песни" : "Все альбомы")
                    .font(.cassetteBody)
                    .foregroundStyle(Color.cassetteAccent)
                    .frame(minHeight: 44)
            }
        }
    }

    // MARK: - Local (downloads) results
    //
    // Isolated in a child view for the same reason as SearchSongResultsSection: it owns a @Query,
    // which must never be read from SearchView's body (see the warning at the top of this file).

    private struct LocalSearchResultsSection: View {
        let query: String
        /// False under the "server unreachable" message: two empty states in a row say nothing more.
        var showsEmptyState = true
        let onAddToPlaylist: (DisplayableSong) -> Void

        @Environment(\.appContainer) private var container
        /// Unfiltered — the active server isn't known when the Query is built, so it's applied at read time.
        @Query private var allTracks: [DownloadedTrack]

        private var tracks: [DownloadedTrack] {
            guard let serverId = container?.serverState.activeServer?.id else { return [] }
            return allTracks.filter { $0.serverId == serverId }
        }

        /// Diacritic- and case-insensitive, so "aime" finds "Aimé" and "orelsan" finds "OrelSan".
        private func matches(_ haystack: String?) -> Bool {
            guard let haystack else { return false }
            return haystack.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }

        private var matchingTracks: [DownloadedTrack] {
            tracks.filter { matches($0.title) || matches($0.artist) || matches($0.album) }
        }

        /// Artists are only offered when their tracks carry an artistId — without one there is nothing
        /// stable to navigate to, and grouping by name alone would merge namesakes.
        private var artists: [ArtistID3] {
            let named = tracks.filter { matches($0.artist) && $0.artistId != nil }
            return Dictionary(grouping: named, by: { $0.artistId! })
                .map { artistId, tracks in
                    ArtistID3(
                        id: artistId,
                        name: tracks[0].artist ?? artistId,
                        albumCount: Set(tracks.compactMap(\.albumId)).count,
                        coverArt: tracks.compactMap(\.coverArtId).first
                    )
                }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }

        private var albums: [AlbumID3] {
            let named = tracks.filter { (matches($0.album) || matches($0.artist)) && $0.albumId != nil }
            return Dictionary(grouping: named, by: { $0.albumId! })
                .map { albumId, tracks in
                    // No year: downloads never persist one.
                    AlbumID3(
                        id: albumId,
                        name: tracks[0].album ?? albumId,
                        songCount: tracks.count,
                        duration: tracks.reduce(0) { $0 + ($1.durationSeconds ?? 0) },
                        artist: tracks[0].artist,
                        artistId: tracks.compactMap(\.artistId).first,
                        coverArt: tracks.compactMap(\.coverArtId).first
                    )
                }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }

        var body: some View {
            let songs = matchingTracks
                .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
                .map { DisplayableSong(from: $0) }
            if songs.isEmpty && artists.isEmpty && albums.isEmpty {
                if showsEmptyState {
                    EmptyStateView(systemImage: "wifi.slash", title: "No Downloaded Matches")
                    .listRowSeparator(.hidden)
                }
            } else {
                if !artists.isEmpty {
                    SearchResultsSection("Artists") {
                        ForEach(artists) { artist in
                            NavigationLink(value: artist) { ArtistRow(artist: artist) }
                        }
                    }
                }
                if !albums.isEmpty {
                    SearchResultsSection("Albums") {
                        ForEach(albums) { album in
                            PinnableLink(value: album) {
                                AlbumRow(
                                    albumId: album.id,
                                    name: album.name,
                                    artist: album.artist,
                                    year: nil,
                                    coverArtId: album.coverArt
                                )
                            }
                        }
                    }
                }
                // Offline the found downloads are the queue: there is no wave to continue from a song.
                SearchSongResultsSection(songs: songs, onAddToPlaylist: onAddToPlaylist, playsWave: false)
            }
        }
    }

    // MARK: - Song results section (isolated to prevent @Query re-renders in SearchView body)

    private struct SearchSongResultsSection: View {
        var title: LocalizedStringKey? = "Songs"
        let songs: [DisplayableSong]
        let onAddToPlaylist: (DisplayableSong) -> Void
        /// Online: a tap plays that song alone and the wave continues from it, like a tap in «Что включить?».
        let playsWave: Bool
        var dimmed = false
        var spinner = false
        /// «Все песни» under the rows, when the server has more than is shown.
        var more: SearchMoreTarget?

        @Environment(\.appContainer) private var container
        @Query private var allFavorites: [FavoriteRecord]

        private var favoriteSongIds: Set<String> {
            Set(allFavorites.map(\.id))
        }

        var body: some View {
            if !songs.isEmpty {
                SearchResultsSection(title, dimmed: dimmed, spinner: spinner) {
                    ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                        SongRow(
                            song: song,
                            index: index + 1,
                            showCoverArt: true,
                            isFavorite: favoriteSongIds.contains("song:\(song.id)"),
                            onAddToPlaylist: { s in onAddToPlaylist(s) }
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            Task {
                                if playsWave {
                                    await container?.waveModel.play(song: song)
                                    return
                                }
                                await container?.play(songs, at: index)
                            }
                        }
                    }
                    if let more { SearchMoreLink(target: more) }
                }
            }
        }
    }

    // MARK: - Search history list

    private struct SearchHistoryListView: View {
        let serverId: String
        @Binding var path: NavigationPath

        @Environment(\.appContainer) private var container
        @Query private var historyEntries: [SearchHistoryEntry]
        @State private var showClearConfirm = false

        init(serverId: String, path: Binding<NavigationPath>) {
            // [DIAG] Time the Query descriptor construction.
            // Note: the actual SwiftData fetch executes later on the main thread
            // when SwiftUI first renders this view — its cost will not appear here.
            let t0 = Date()
            self.serverId = serverId
            self._path = path
            var descriptor = FetchDescriptor<SearchHistoryEntry>(
                sortBy: [SortDescriptor(\.visitedAt, order: .reverse)]
            )
            descriptor.fetchLimit = 50
            _historyEntries = Query(descriptor)
            Logger.ui.debug("[SEARCH-OPEN] SearchHistoryListView.init done — \(Int(Date().timeIntervalSince(t0) * 1000))ms")
        }

        private var serverHistory: [SearchHistoryEntry] {
            historyEntries.filter { $0.serverId == serverId }
        }

        var body: some View {
            let _ = Self._printChanges()
            // [DIAG] Log raw @Query result count and cost of the in-process serverHistory filter.
            // historyEntries.count > 0 here means the SwiftData fetch already ran (on main thread).
            // If filter time >> 0ms with large historyEntries, add serverId predicate to @Query.
            let bodyStart = CFAbsoluteTimeGetCurrent()
            let history = serverHistory
            let rowsData = history.map { SearchHistoryRowData(entry: $0) }
            let filterMs = Int((CFAbsoluteTimeGetCurrent() - bodyStart) * 1000)
            let _ = Logger.ui.debug("[SEARCH-OPEN] SearchHistoryListView.body — @Query:\(historyEntries.count) server-filtered:\(history.count) filter:\(filterMs)ms")
            let _ = { if filterMs > 16 { Logger.ui.warning("[BODY-SLOW] SearchHistoryListView filter=\(filterMs)ms (main thread)") } }()
            if history.isEmpty {
                // The title and the field below already say «Поиск».
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 48, weight: .light))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    Section {
                        LazyVStack(spacing: 0) {
                            ForEach(rowsData) { rowData in
                                Button {
                                    let target = SearchHistoryNavTarget(
                                        itemId: rowData.itemId,
                                        itemType: rowData.itemType,
                                        displayName: rowData.displayName,
                                        coverArtId: rowData.coverArtId
                                    )
                                    Task {
                                        await container?.searchHistoryService.record(
                                            itemId: rowData.itemId, itemType: rowData.itemType,
                                            displayName: rowData.displayName, coverArtId: rowData.coverArtId,
                                            serverId: serverId
                                        )
                                    }
                                    path.append(target)
                                } label: {
                                    SearchHistoryEntryRow(data: rowData)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                    } header: {
                        HStack {
                            Text("Recent")
                                .font(.cassetteSectionTitle)
                                .foregroundStyle(.primary)
                            Spacer()
                            Button("Clear") {
                                showClearConfirm = true
                            }
                            .font(.cassetteBody)
                            .foregroundStyle(Color.cassetteAccent)
                        }
                        .textCase(nil)
                    }
                }
                .listStyle(.plain)
                // [DIAG] Fires after the List is on-screen — gap between body log and this
                // log is the main-thread cost of the @Query fetch + SwiftUI layout pass.
                .onAppear {
                    Logger.ui.debug("[SEARCH-OPEN] SearchHistoryListView appeared — \(history.count) row(s) visible")
                }
                // Clearing search history is destructive with no undo, so gate it behind a confirmation.
                // A centered .alert (popin) is used here — intentionally diverging from the playlist
                // delete's bottom action-sheet. The clear runs ONLY on confirm; Cancel leaves the history
                // intact. .alert is a centered modal on both iOS and macOS.
                .alert("Clear search history?", isPresented: $showClearConfirm) {
                    Button("Clear", role: .destructive) {
                        Task { await container?.searchHistoryService.clear(serverId: serverId) }
                    }
                    Button("Cancel", role: .cancel) {}
                }
            }
        }
    }

    // MARK: - History recording wrapper

    private struct HistoryRecordingView<Content: View>: View {
        let action: () async -> Void
        @ViewBuilder let content: () -> Content
        var body: some View {
            content().task { await action() }
        }
    }
}

/// Re-runs the search when the query changes, and again when the user scopes browsing to a
/// different library so the results on screen match what the rest of the app is showing.
private struct SearchScopeKey: Hashable {
    let query: String
    let musicFolderId: String?
    /// Сеть пропала или вернулась: тот же запрос ищется заново.
    let connectionChanges: Int
}

private struct ConnectionProbe: View {
    @Environment(\.appContainer) private var container
    let onChange: () -> Void

    var body: some View {
        Color.clear.onChange(of: container?.serverState.isOnline) { onChange() }
    }
}

/// A results section whose title scrolls away with its rows. A plain list pins section headers,
/// and on iOS 26 the pinned header has no background, so it is drawn over the row under it.
struct SearchResultsSection<Content: View>: View {
    /// `nil`: rows without a title row.
    let title: LocalizedStringKey?
    /// The rows belong to an older query while a newer one is in flight.
    let dimmed: Bool
    /// Small spinner in the title row: a newer query is in flight.
    let spinner: Bool
    @ViewBuilder let content: Content

    init(_ title: LocalizedStringKey?, dimmed: Bool = false, spinner: Bool = false, @ViewBuilder content: () -> Content) {
        self.title = title
        self.dimmed = dimmed
        self.spinner = spinner
        self.content = content()
    }

    var body: some View {
        Section {
            if let title {
                HStack {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    if spinner {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                .listRowSeparator(.hidden)
            }
            content
                .listRowSeparator(title == nil ? .hidden : .automatic, edges: .top)
                .opacity(dimmed ? 0.5 : 1)
                .overlay(alignment: .trailing) {
                    if title == nil, spinner { ProgressView().controlSize(.small) }
                }
        }
    }
}
