// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI
import SwiftData
import SwiftSonic

struct HomeView: View {
    @Environment(\.appContainer) private var container
    @Environment(\.modelContext) private var modelContext
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Query(sort: \PinnedItem.sortOrder) private var allPinnedItems: [PinnedItem]
    @Query private var recentDownloadedAlbums: [DownloadedAlbum]
    @Query private var recentDownloadedPlaylists: [DownloadedPlaylist]
    init() {
        var albumDescriptor = FetchDescriptor<DownloadedAlbum>(
            sortBy: [SortDescriptor(\DownloadedAlbum.downloadedAt, order: .reverse)]
        )
        albumDescriptor.fetchLimit = 24
        _recentDownloadedAlbums = Query(albumDescriptor)

        var playlistDescriptor = FetchDescriptor<DownloadedPlaylist>(
            sortBy: [SortDescriptor(\DownloadedPlaylist.downloadedAt, order: .reverse)]
        )
        playlistDescriptor.fetchLimit = 24
        _recentDownloadedPlaylists = Query(playlistDescriptor)
    }

    @State private var viewModel: HomeViewModel?
    @State private var showCreatePlaylist = false
    @State private var navigateToSettings = false
    @State private var navigateToAllAlbums = false
    // Local mutable copy for smooth drag-to-reorder; synced from @Query on count changes.
    @State private var localPinnedItems: [PinnedItem] = []
    @State private var dropTargetId: String?
    private let recentColumns = [
        // Top-aligned: a two-line title must not push its neighbour's cover down off the row line.
        GridItem(.adaptive(minimum: 140, maximum: 180), spacing: CassetteSpacing.m, alignment: .top)
    ]
    private var pinnedColumns: [GridItem] {
        horizontalSizeClass == .regular
            ? [GridItem(.adaptive(minimum: CassetteLayout.pinnedCoverMinimum,
                                 maximum: CassetteLayout.pinnedCoverMaximum), spacing: CassetteSpacing.m)]
            : Array(repeating: GridItem(.flexible()), count: 3)
    }

    private var isOnline: Bool { container?.serverState.isOnline == true }

    private func reload() async {
        guard isOnline else { return }
        await viewModel?.load()
        #if os(iOS)
        if horizontalSizeClass != .regular { await viewModel?.loadLibraryArtwork() }
        #endif
    }

    private var recentDownloadedItems: [DownloadedItem] {
        let albumItems = recentDownloadedAlbums.map {
            DownloadedItem(
                id: "album:\($0.albumId)",
                itemId: $0.albumId,
                type: .album,
                name: $0.name,
                subtitle: $0.artist ?? "",
                coverArtId: $0.coverArtId,
                downloadedAt: $0.downloadedAt
            )
        }
        let playlistItems = recentDownloadedPlaylists.map {
            DownloadedItem(
                id: "playlist:\($0.playlistId)",
                itemId: $0.playlistId,
                type: .playlist,
                name: $0.name,
                subtitle: "",
                coverArtId: $0.coverArtId,
                downloadedAt: $0.downloadedAt
            )
        }
        return (albumItems + playlistItems)
            .sorted { $0.downloadedAt > $1.downloadedAt }
            .prefix(24)
            .map { $0 }
    }

    private var visiblePinnedItems: [PinnedItem] {
        guard container?.serverState.isOnline != true else { return localPinnedItems }
        return localPinnedItems.filter { isAvailableOffline($0) }
    }

    private func isAvailableOffline(_ item: PinnedItem) -> Bool {
        let itemId = item.itemId
        switch PinnedItemType(rawValue: item.itemType) {
        case .album:
            let descriptor = FetchDescriptor<DownloadedAlbum>(
                predicate: #Predicate { $0.albumId == itemId }
            )
            return (try? modelContext.fetch(descriptor).first) != nil
        case .playlist:
            let descriptor = FetchDescriptor<DownloadedPlaylist>(
                predicate: #Predicate { $0.playlistId == itemId }
            )
            return (try? modelContext.fetch(descriptor).first) != nil
        case .none:
            return false
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CassetteSpacing.xxxl) {
                #if os(iOS)
                // Вход в медиатеку стоит первым и компактным, чтобы первый экран отдать музыке.
                if horizontalSizeClass != .regular {
                    librarySection
                }
                if !visiblePinnedItems.isEmpty {
                    pinnedSection
                }
                #endif
                #if os(macOS)
                macOSCarousels
                #else
                recentlySection
                #endif
            }
            .padding(.horizontal, CassetteSpacing.l)
            .padding(.top, CassetteSpacing.m)
            .padding(.bottom, CassetteSpacing.xl)
        }
        .refreshable { await reload() }
        .miniPlayerBottomMargin()
        .navigationTitle(Text(verbatim: "Главная"))
        .toolbar {
            #if !os(macOS)
            // Renders nothing unless the server exposes more than one library.
            ToolbarItem(placement: .automatic) {
                MusicFolderScopePicker()
            }
            ToolbarItem(placement: .automatic) {
                Menu {
                    Button { showCreatePlaylist = true } label: {
                        Label { Text(verbatim: "Новый плейлист") } icon: { Image(systemName: "plus") }
                    }
                    .disabled(!isOnline)
                    Button { navigateToSettings = true } label: {
                        Label { Text(verbatim: "Настройки") } icon: { Image(systemName: "gear") }
                    }
                } label: {
                    Label("More", systemImage: "ellipsis")
                }
            }
            #endif
        }
        .sheet(isPresented: $showCreatePlaylist) { CreatePlaylistSheet { _ in } }
        .navigationDestination(isPresented: $navigateToSettings) { SettingsView() }
        #if os(macOS)
        .navigationDestination(isPresented: $navigateToAllAlbums) { AlbumsListView() }
        #endif
        #if os(iOS)
        .navigationDestination(for: HomeDestination.self) { destination in
            HomeDestinationView(destination: destination)
        }
        #endif
        .onAppear { localPinnedItems = allPinnedItems }
        .onChange(of: allPinnedItems.count) { _, _ in localPinnedItems = allPinnedItems }
        .task(id: container?.serverState.libraryLoadKey) {
            guard let svc = container?.libraryService else { return }
            if viewModel == nil { viewModel = HomeViewModel(libraryService: svc) }
            await reload()
        }
        #if os(iOS)
        // Warms the album list behind the «Альбомы» tile: the server takes seconds to build it,
        // and the list then opens on it instead of a spinner.
        .task(id: container?.serverState.libraryLoadKey) {
            guard horizontalSizeClass != .regular, container?.serverState.isOnline == true else { return }
            _ = try? await container?.libraryService.allAlbums()
        }
        #endif
    }

    // MARK: - macOS carousels

    #if os(macOS)
    @ViewBuilder
    private var macOSCarousels: some View {
        VStack(alignment: .leading, spacing: 32) {
            if isOnline {
                smartShuffleCard
            }
            if let vm = viewModel {
                if vm.isLoading && vm.recentAlbums.isEmpty && vm.recentlyPlayed.isEmpty && vm.mostPlayed.isEmpty {
                    ProgressView("Loading your library...")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                } else if let error = vm.error, vm.recentAlbums.isEmpty {
                    EmptyStateView(
                        systemImage: "exclamationmark.triangle",
                        title: "Unable to Load",
                        subtitle: LocalizedStringKey(error.displayMessage),
                        action: error.retryAction { Task { await vm.load() } }
                    )
                } else if !vm.isLoading && vm.recentAlbums.isEmpty && vm.recentlyPlayed.isEmpty && vm.mostPlayed.isEmpty {
                    EmptyStateView(
                        systemImage: "music.note.list",
                        title: "No music yet",
                        subtitle: "Add some music to your server to get started"
                    )
                } else {
                    VStack(alignment: .leading, spacing: 32) {
                        if !vm.recentAlbums.isEmpty {
                            CarouselSection(title: "Recently Added", onSeeAll: {
                                #if os(macOS)
                                NotificationCenter.default.post(name: .cassetteSelectAlbums, object: nil)
                                #else
                                navigateToAllAlbums = true
                                #endif
                            }) {
                                ForEach(vm.recentAlbums) { album in
                                    CarouselAlbumCard(album: album)
                                }
                            }
                        }
                        if !vm.recentlyPlayed.isEmpty {
                            CarouselSection(title: "Recently Played") {
                                ForEach(vm.recentlyPlayed) { album in
                                    CarouselAlbumCard(album: album)
                                }
                            }
                        }
                        if !vm.mostPlayed.isEmpty {
                            CarouselSection(title: "Most Played") {
                                ForEach(vm.mostPlayed) { album in
                                    CarouselAlbumCard(album: album)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
        }
    }

    private var isSmartShuffleActive: Bool { container?.playerState.isSmartShuffleActive == true }

    private var smartShuffleCard: some View {
        Button {
            Task { await SmartShuffleControl.toggle(container) }
        } label: {
            HStack(spacing: CassetteSpacing.s) {
                Image(systemName: isSmartShuffleActive ? "sparkles" : "shuffle.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Color.cassetteAccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(isSmartShuffleActive ? "Exit Smart Shuffle" : "Smart Shuffle")
                        .font(.cassetteCellTitle)
                    Text("A random mix from your library")
                        .font(.cassetteCaption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: isSmartShuffleActive ? "stop.fill" : "play.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.cassetteAccent)
            }
            .padding(CassetteSpacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.cassetteAccent.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: CassetteCornerRadius.standard, style: .continuous))
            .foregroundStyle(.primary)
        }
        .buttonStyle(.plain)
    }
    #endif

    // MARK: - Pinned section

    private var pinnedSection: some View {
        VStack(alignment: .leading, spacing: CassetteSpacing.m) {
            Text(verbatim: "Закреплённые")
                .font(.cassetteHomeSectionTitle)
            LazyVGrid(columns: pinnedColumns, spacing: CassetteSpacing.m) {
                ForEach(visiblePinnedItems) { item in
                    HomePinnedCard(item: item)
                        .scaleEffect(dropTargetId == item.id ? 1.05 : 1.0)
                        .animation(.snappy(duration: 0.2), value: dropTargetId)
                        .draggable(item.id)
                        .dropDestination(for: String.self) { droppedIds, _ in
                            guard let sourceId = droppedIds.first,
                                  sourceId != item.id,
                                  let sourceIdx = localPinnedItems.firstIndex(where: { $0.id == sourceId }),
                                  let destIdx = localPinnedItems.firstIndex(where: { $0.id == item.id })
                            else { return false }
                            withAnimation(.snappy(duration: 0.3)) {
                                localPinnedItems.move(
                                    fromOffsets: IndexSet(integer: sourceIdx),
                                    toOffset: destIdx > sourceIdx ? destIdx + 1 : destIdx
                                )
                            }
                            container?.pinService.reorder(items: localPinnedItems)
                            return true
                        } isTargeted: { targeted in
                            dropTargetId = targeted ? item.id : nil
                        }
                }
            }
        }
    }

    // MARK: - Library section

    #if os(iOS)
    /// Шесть разделов сеткой 2×3, все плитки одного размера, частые идут первыми по порядку.
    /// Самая длинная подпись не влезает в пол-ширины (крупный текст) → один столбец.
    private var librarySection: some View {
        let entries = HomeLibraryEntry.all
        let artwork = libraryArtwork
        return ViewThatFits(in: .horizontal) {
            VStack(spacing: CassetteSpacing.s) {
                ForEach(0..<entries.count / 2, id: \.self) { row in
                    EqualWidthRow(spacing: CassetteSpacing.s) {
                        ForEach(Array(entries[row * 2..<row * 2 + 2])) { entry in
                            HomeLibraryTile(entry: entry, artwork: artwork[entry.destination])
                        }
                    }
                }
            }
            VStack(spacing: CassetteSpacing.s) {
                ForEach(entries) { entry in
                    HomeLibraryTile(entry: entry, artwork: artwork[entry.destination])
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: "Медиатека"))
    }

    /// Обложка в плитку берётся из самого раздела; одна обложка не повторяется в двух плитках.
    private var libraryArtwork: [HomeDestination: HomeLibraryArtwork] {
        var used = Set<String>()
        func pick(_ candidates: [String?]) -> HomeLibraryArtwork? {
            guard let id = candidates.lazy.compactMap({ $0 }).first(where: { !used.contains($0) }) else { return nil }
            used.insert(id)
            return .cover(id)
        }
        let vm = viewModel
        var artwork: [HomeDestination: HomeLibraryArtwork] = [:]
        artwork[.libraryFavorites] = pick([vm?.latestFavoriteCoverArtId])
        // Загрузки: обложка последней загруженной; пусто → глиф загрузки, чтобы плитка не выглядела сломанной.
        if let latest = recentDownloadedItems.first {
            let id = latest.coverArtId ?? latest.itemId
            used.insert(id)
            artwork[.libraryDownloads] = .cover(id)
        } else {
            artwork[.libraryDownloads] = .symbol("arrow.down.circle")
        }
        artwork[.libraryAlbums] = pick((vm?.recentAlbums ?? []).map { $0.coverArt ?? $0.id })
        artwork[.librarySongs] = pick(((vm?.recentlyPlayed ?? []) + (vm?.mostPlayed ?? [])).map { $0.coverArt ?? $0.id })
        artwork[.libraryArtists] = pick([vm?.topArtistCoverArtId])
        if let playlist = vm?.firstPlaylist { artwork[.libraryPlaylists] = .playlist(playlist) }
        return artwork
    }
    #endif

    // MARK: - Recently section (online = Recently Added, offline = Recently Downloaded)

    @ViewBuilder
    private var recentlySection: some View {
        if isOnline {
            if let vm = viewModel, let error = vm.error, vm.recentAlbums.isEmpty, !vm.isLoading {
                EmptyStateView(
                    systemImage: "exclamationmark.triangle",
                    title: "Главная не загрузилась",
                    subtitle: LocalizedStringKey(error.displayMessage),
                    action: error.retryAction { Task { await reload() } }
                )
            } else if let vm = viewModel, !vm.recentAlbums.isEmpty || vm.isLoading {
                VStack(alignment: .leading, spacing: CassetteSpacing.m) {
                    Text(verbatim: "Недавно добавленные")
                        .font(.cassetteHomeSectionTitle)
                    if vm.isLoading && vm.recentAlbums.isEmpty {
                        LazyVGrid(columns: recentColumns, spacing: CassetteSpacing.m) {
                            ForEach(0..<6, id: \.self) { _ in SkeletonAlbumCard() }
                        }
                    } else {
                        LazyVGrid(columns: recentColumns, spacing: CassetteSpacing.m) {
                            ForEach(vm.recentAlbums) { album in
                                NavigationLink(value: HomeDestination.album(album)) {
                                    HomeAlbumCell(album: album)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: CassetteSpacing.m) {
                Text(verbatim: "Недавно загруженные")
                    .font(.cassetteHomeSectionTitle)
                if recentDownloadedItems.isEmpty {
                    EmptyStateView(
                        systemImage: "arrow.down.circle",
                        title: "Загрузок пока нет",
                        subtitle: "Здесь появятся альбомы и плейлисты, которые ты скачаешь"
                    )
                } else {
                    LazyVGrid(columns: recentColumns, spacing: CassetteSpacing.m) {
                        ForEach(recentDownloadedItems) { item in
                            let dest: HomeDestination = item.type == .album
                                ? .albumById(id: item.itemId, name: item.name, subtitle: item.subtitle, coverArtId: item.coverArtId, hasZoomSource: false)
                                : .playlistById(id: item.itemId, name: item.name, coverArtId: item.coverArtId, hasZoomSource: false)
                            HomeDownloadedItemCard(item: item, destination: dest)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - HomePinnedCard

private struct HomePinnedCard: View {
    let item: PinnedItem
    @Environment(\.appContainer) private var container
    @Environment(\.modelContext) private var modelContext
    @Environment(ArtworkImageCache.self) private var artworkImageCache
    @Environment(DominantColorExtractor.self) private var colorExtractor
    @State private var coverImage: PlatformImage?

    private var homeNavDestination: HomeDestination {
        switch PinnedItemType(rawValue: item.itemType) {
        case .album:
            .albumById(id: item.itemId, name: item.displayName, subtitle: item.displaySubtitle, coverArtId: item.coverArtId, hasZoomSource: false)
        case .playlist:
            .playlistById(id: item.itemId, name: item.displayName, coverArtId: item.coverArtId, hasZoomSource: false)
        case .none:
            .albumById(id: item.itemId, name: item.displayName, subtitle: item.displaySubtitle, coverArtId: item.coverArtId, hasZoomSource: false)
        }
    }

    var body: some View {
        NavigationLink(value: homeNavDestination) {
            VStack(alignment: .leading, spacing: CassetteSpacing.xs) {
                GeometryReader { geo in
                    if PinnedItemType(rawValue: item.itemType) == .playlist {
                        PlaylistCoverThumbnail(playlistId: item.itemId, serverId: item.serverId, coverArtId: item.coverArtId ?? item.itemId, title: item.displayName, size: geo.size.width)
                    } else {
                        CoverArtView(id: item.coverArtId ?? item.itemId, size: Int(geo.size.width * 2))
                            .frame(width: geo.size.width, height: geo.size.width)
                            .cassetteCoverStyle(cornerRadius: CassetteCornerRadius.standard)
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                Text(item.displayName)
                    .font(.cassetteCaption)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !item.displaySubtitle.isEmpty {
                    Text(item.displaySubtitle)
                        .font(.cassetteCaption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .buttonStyle(.plain)
        .onAppear {
            Task { coverImage = await artworkImageCache.load(coverArtId: item.coverArtId ?? item.itemId) }
        }
        .lazyCollectionContextMenu(
            itemType: PinnedItemType(rawValue: item.itemType) ?? .album,
            itemId: item.itemId,
            displayName: item.displayName,
            displaySubtitle: item.displaySubtitle,
            coverArtId: item.coverArtId,
            coverImage: coverImage,
            favoriteType: item.itemType == PinnedItemType.album.rawValue ? .album : nil
        ) {
            let itemId = item.itemId
            switch PinnedItemType(rawValue: item.itemType) {
            case .album:
                if container?.serverState.isOnline == true,
                   let detail = try? await container?.libraryService.album(id: itemId) {
                    return detail.song?.map { DisplayableSong(from: $0) } ?? []
                }
                let tracks = (try? modelContext.fetch(
                    FetchDescriptor<DownloadedTrack>(
                        predicate: #Predicate { $0.albumId == itemId }
                    )
                )) ?? []
                return tracks
                    .sorted { ($0.trackNumber ?? Int.max) < ($1.trackNumber ?? Int.max) }
                    .map { DisplayableSong(from: $0) }
            case .playlist:
                if container?.serverState.isOnline == true,
                   let detail = try? await container?.libraryService.playlist(id: itemId) {
                    return (detail.entry ?? []).map { DisplayableSong(from: $0) }
                }
                let playlists = (try? modelContext.fetch(
                    FetchDescriptor<DownloadedPlaylist>(
                        predicate: #Predicate { $0.playlistId == itemId }
                    )
                )) ?? []
                let songIds = playlists.first?.songIds ?? []
                let allTracks = (try? modelContext.fetch(FetchDescriptor<DownloadedTrack>())) ?? []
                let trackBySongId = Dictionary(
                    allTracks.map { ($0.songId, $0) },
                    uniquingKeysWith: { first, _ in first }
                )
                return songIds.compactMap { trackBySongId[$0] }.map { DisplayableSong(from: $0) }
            case .none:
                return []
            }
        }
    }
}

// MARK: - Library entry

#if os(iOS)
private struct HomeLibraryEntry: Identifiable {
    let title: String
    let destination: HomeDestination
    var id: String { title }

    /// Порядок = частота: Альбомы, Любимое, Плейлисты первыми.
    static var all: [HomeLibraryEntry] {
        [
            HomeLibraryEntry(title: "Альбомы", destination: .libraryAlbums),
            HomeLibraryEntry(title: "Любимое", destination: .libraryFavorites),
            HomeLibraryEntry(title: "Плейлисты", destination: .libraryPlaylists),
            HomeLibraryEntry(title: "Исполнители", destination: .libraryArtists),
            HomeLibraryEntry(title: "Песни", destination: .librarySongs),
            HomeLibraryEntry(title: "Загрузки", destination: .libraryDownloads),
        ]
    }
}

private enum HomeLibraryArtwork {
    case cover(String)
    case playlist(Playlist)
    /// Системный глиф вместо обложки, когда в разделе пусто.
    case symbol(String)
}

/// Плитка раздела: настоящая обложка из раздела слева, подпись влево.
private struct HomeLibraryTile: View {
    let entry: HomeLibraryEntry
    let artwork: HomeLibraryArtwork?

    var body: some View {
        NavigationLink(value: entry.destination) {
            HStack(spacing: CassetteSpacing.m) {
                HomeLibraryThumbnail(artwork: artwork, circular: entry.destination == .libraryArtists)
                Text(verbatim: entry.title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .padding(HomeLibraryThumbnail.inset)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(HomeLibraryTileStyle())
    }
}

/// Обложка 44 pt с отступом 6 от края плитки: радиус 12 − 6 = 6, углы концентричны плитке.
/// У исполнителя фото круглое, как в списке исполнителей. Пока обложки нет, тихий квадрат без значка.
private struct HomeLibraryThumbnail: View {
    static let inset: CGFloat = 6
    private static let size: CGFloat = 44
    let artwork: HomeLibraryArtwork?
    let circular: Bool

    var body: some View {
        let radius = CassetteCornerRadius.large - Self.inset
        Group {
            switch artwork {
            case .cover(let id):
                CoverArtView(id: id, size: Int(Self.size * 2), placeholderSystemImage: circular ? "person.fill" : "music.note")
            case .playlist(let playlist):
                PlaylistCoverThumbnail(
                    playlistId: playlist.id,
                    serverId: nil,
                    coverArtId: playlist.coverArt ?? playlist.id,
                    title: playlist.name,
                    size: Self.size,
                    cornerRadius: radius
                )
            case .symbol(let name):
                // Размер глифа фиксирован: квадрат 44 pt не растёт с крупным текстом.
                Image(systemName: name)
                    .font(.system(size: 20))
                    .foregroundStyle(Color(uiColor: .secondaryLabel))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(uiColor: .tertiarySystemFill))
            case nil:
                Color(uiColor: .tertiarySystemFill)
            }
        }
        .frame(width: Self.size, height: Self.size)
        .clipShape(circular ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: radius, style: .continuous)))
        .accessibilityHidden(true)
    }
}

/// Нажатое как у системной ячейки: подложка сразу на ступень светлее, отпускание гаснет.
private struct HomeLibraryTileStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: CassetteCornerRadius.large, style: .continuous)
        configuration.label
            .background(
                configuration.isPressed ? Color(uiColor: .systemGray4) : Color(uiColor: .secondarySystemBackground),
                in: shape
            )
            .contentShape(shape)
            .animation(configuration.isPressed ? nil : .easeOut(duration: 0.2), value: configuration.isPressed)
    }
}

/// Ряд ячеек одной ширины. Идеальная ширина = самая широкая ячейка × число ячеек, поэтому
/// ViewThatFits уходит на запасную раскладку, как только самая длинная подпись перестаёт влезать.
private struct EqualWidthRow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let gaps = spacing * CGFloat(subviews.count - 1)
        let widest = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        let width = proposal.width ?? widest * CGFloat(subviews.count) + gaps
        let cell = (width - gaps) / CGFloat(subviews.count)
        let height = subviews.map { $0.sizeThatFits(ProposedViewSize(width: cell, height: nil)).height }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let gaps = spacing * CGFloat(subviews.count - 1)
        let cell = (bounds.width - gaps) / CGFloat(subviews.count)
        for (index, subview) in subviews.enumerated() {
            let x = bounds.minX + CGFloat(index) * (cell + spacing)
            subview.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: cell, height: bounds.height))
        }
    }
}
#endif

private extension Font {
    /// Заголовки музыки на Главной крупнее подписей разделов: экран про обложки, не про навигацию.
    static let cassetteHomeSectionTitle = Font.system(.title3, weight: .bold)
}

// MARK: - HomeDownloadedItemCard

private struct HomeDownloadedItemCard: View {
    let item: DownloadedItem
    let destination: HomeDestination
    @Environment(\.modelContext) private var modelContext
    @Environment(ArtworkImageCache.self) private var artworkImageCache
    @State private var coverImage: PlatformImage?

    var body: some View {
        NavigationLink(value: destination) {
            VStack(alignment: .leading, spacing: CassetteSpacing.xs) {
                GeometryReader { geo in
                    if item.type == .playlist {
                        PlaylistCoverThumbnail(playlistId: item.itemId, serverId: nil, coverArtId: item.coverArtId ?? item.itemId, title: item.name, size: geo.size.width)
                    } else {
                        CoverArtView(id: item.coverArtId ?? item.itemId, size: Int(geo.size.width * 2))
                            .frame(width: geo.size.width, height: geo.size.width)
                            .cassetteCoverStyle(cornerRadius: CassetteCornerRadius.standard)
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                Text(item.name)
                    .font(.cassetteCaption)
                    .fontWeight(.semibold)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !item.subtitle.isEmpty {
                    Text(item.subtitle)
                        .font(.cassetteCaption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .buttonStyle(.plain)
        .onAppear {
            Task { coverImage = await artworkImageCache.load(coverArtId: item.coverArtId ?? item.itemId) }
        }
        .lazyCollectionContextMenu(
            itemType: item.type == .album ? .album : .playlist,
            itemId: item.itemId,
            displayName: item.name,
            displaySubtitle: item.subtitle,
            coverArtId: item.coverArtId,
            coverImage: coverImage,
            favoriteType: item.type == .album ? .album : nil
        ) {
            switch item.type {
            case .album:
                let aid = item.itemId
                let tracks = (try? modelContext.fetch(
                    FetchDescriptor<DownloadedTrack>(
                        predicate: #Predicate { $0.albumId == aid }
                    )
                )) ?? []
                return tracks
                    .sorted { ($0.trackNumber ?? Int.max) < ($1.trackNumber ?? Int.max) }
                    .map { DisplayableSong(from: $0) }
            case .playlist:
                let pid = item.itemId
                let playlists = (try? modelContext.fetch(
                    FetchDescriptor<DownloadedPlaylist>(
                        predicate: #Predicate { $0.playlistId == pid }
                    )
                )) ?? []
                let songIds = playlists.first?.songIds ?? []
                let allTracks = (try? modelContext.fetch(FetchDescriptor<DownloadedTrack>())) ?? []
                let trackBySongId = Dictionary(
                    allTracks.map { ($0.songId, $0) },
                    uniquingKeysWith: { first, _ in first }
                )
                return songIds.compactMap { trackBySongId[$0] }.map { DisplayableSong(from: $0) }
            }
        }
    }
}

// MARK: - DownloadedItem

private nonisolated struct DownloadedItem: Identifiable, Sendable {
    nonisolated enum ItemType: Sendable {
        case album
        case playlist
    }
    let id: String
    let itemId: String
    let type: ItemType
    let name: String
    let subtitle: String
    let coverArtId: String?
    let downloadedAt: Date
}

// MARK: - HomeAlbumCell

private struct HomeAlbumCell: View {
    let album: AlbumID3

    @Environment(\.appContainer) private var container
    @Environment(ArtworkImageCache.self) private var artworkImageCache
    @State private var coverImage: PlatformImage?

    var body: some View {
        VStack(alignment: .leading, spacing: CassetteSpacing.xs) {
            GeometryReader { geo in
                CoverArtView(id: album.coverArt ?? album.id, size: Int(geo.size.width * 2))
                    .frame(width: geo.size.width, height: geo.size.width)
                    .cassetteCoverStyle(cornerRadius: CassetteCornerRadius.standard)
            }
            .aspectRatio(1, contentMode: .fit)
            Text(album.name)
                .font(.cassetteCaption)
                .fontWeight(.semibold)
                .lineLimit(2)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let artist = album.artist {
                Text(artist)
                    .font(.cassetteCaption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .task(id: album.id) {
            coverImage = await artworkImageCache.load(coverArtId: album.coverArt ?? album.id)
        }
        .lazyCollectionContextMenu(
            itemType: .album,
            itemId: album.id,
            displayName: album.name,
            displaySubtitle: album.artist ?? "",
            coverArtId: album.coverArt,
            coverImage: coverImage,
            favoriteType: .album
        ) {
            let detail = try await container?.libraryService.album(id: album.id)
            return (detail?.song ?? []).map { DisplayableSong(from: $0) }
        }
    }
}
