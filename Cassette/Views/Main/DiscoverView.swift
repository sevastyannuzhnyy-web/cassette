// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI
import SwiftSonic

struct DiscoverView: View {
    @Environment(\.appContainer) private var container
    @Environment(ArtworkImageCache.self) private var artworkImageCache
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var vm: DiscoverViewModel?
    @State private var yearlyPlaylists: [WrappedYearlyPlaylist] = []
    @State private var radioStations: [InternetRadioStation] = []
    #if os(macOS)
    @State private var selectedRelease: AlbumRecommendation?
    #endif
    @State private var showAllFreshReleases = false
    @State private var allReleasesVM: AllFreshReleasesViewModel?
    @State private var isListenBrainzConnected: Bool = false
    /// Moods that have a server playlist to open. Empty when AudioMuse is unconfigured or has
    /// never completed a sync — the section then disappears entirely rather than showing dead tiles.
    @State private var availableMoods: [(mood: Mood, playlistId: String)] = []

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: CassetteSpacing.l) {
                if let vm {
                    let freshReleases = vm.freshReleasesBlock(isConnected: isListenBrainzConnected)
                    if vm.isErrorState {
                        errorBanner(vm: vm)
                    } else {
                        if freshReleases == .loading || freshReleases == .releases {
                            freshReleasesSection(vm: vm)
                        }
                        recentlyPlayedSection(vm: vm)
                        mostPlayedSection(vm: vm)
                    }
                    smartShuffleSection
                    moodsSection
                    wrappedSection
                    internetRadioSection
                    if freshReleases == .invite, !vm.isErrorState { listenBrainzInvite }
                }
            }
            .padding(.vertical, CassetteSpacing.m)
            .animation(
                reduceMotion ? nil : .default,
                value: vm?.freshReleasesBlock(isConnected: isListenBrainzConnected)
            )
        }
        .miniPlayerBottomMargin()
        .cassetteContentWidth()
        .navigationTitle("Discover")
        .task(id: container?.serverState.activeServer?.selectedMusicFolderId) {
            guard let container else { return }
            // Known before the first section is drawn, so nothing moves when it turns out.
            isListenBrainzConnected = await container.listenBrainzService.currentSnapshot().isEnabled
            if vm == nil {
                vm = DiscoverViewModel(
                    libraryService: container.libraryService,
                    recommendationService: container.recommendationService
                )
            }
            if allReleasesVM == nil {
                allReleasesVM = AllFreshReleasesViewModel(recommendationService: container.recommendationService)
            }
            await vm?.load()
            if isListenBrainzConnected { await vm?.loadFreshReleases() }
            radioStations = (try? await container.radioService.listStations(forceRefresh: false)) ?? []
            guard let serverId = container.serverState.activeServer?.id.uuidString else { return }
            yearlyPlaylists = await container.wrappedPlaylistService.fetchYearlyPlaylists(serverId: serverId)
            await refreshMoods(serverId: serverId)
        }
        .refreshable {
            await vm?.load(forceRefresh: true)
            isListenBrainzConnected = await container?.listenBrainzService.currentSnapshot().isEnabled ?? false
            if isListenBrainzConnected { await vm?.loadFreshReleases() }
            radioStations = (try? await container?.radioService.listStations(forceRefresh: true)) ?? []
        }
        #if os(iOS)
        .navigationDestination(for: AlbumRecommendation.self) { release in
            FreshReleaseDetailView(
                release: release,
                providers: container?.externalProvidersStore.load() ?? []
            )
        }
        #else
        .sheet(isPresented: Binding(
            get: { selectedRelease != nil },
            set: { if !$0 { selectedRelease = nil } }
        )) {
            if let release = selectedRelease {
                NavigationStack {
                    FreshReleaseDetailView(release: release, providers: container?.externalProvidersStore.load() ?? [])
                }
            }
        }
        #endif
        .navigationDestination(isPresented: $showAllFreshReleases) {
            if let vm = allReleasesVM {
                AllFreshReleasesView(vm: vm)
            }
        }
    }

    // MARK: - Moods

    @ViewBuilder
    private var moodsSection: some View {
        if !availableMoods.isEmpty {
            VStack(alignment: .leading, spacing: CassetteSpacing.s) {
                Text("Moods")
                    .font(.cassetteSectionTitle)
                    .padding(.horizontal, CassetteLayout.discoverEdge)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: CassetteSpacing.s) {
                        ForEach(availableMoods, id: \.mood) { entry in
                            MoodCard(mood: entry.mood, playlistId: entry.playlistId)
                        }
                    }
                    .padding(.horizontal, CassetteLayout.discoverEdge)
                }
            }
        }
    }

    /// Runs the weekly sync if it is due, then reads back whichever moods now have a playlist.
    ///
    /// Deliberately awaited inside the screen's own task rather than fired and forgotten: the sync
    /// is a no-op on all but one launch a week, and on that launch the section should populate
    /// before the user scrolls past it.
    private func refreshMoods(serverId: String) async {
        guard let service = container?.moodPlaylistService else { return }
        _ = await BackgroundActivity.run("mood-playlists") {
            await service.runWeeklySyncIfNeeded(serverId: serverId)
        }
        var found: [(mood: Mood, playlistId: String)] = []
        for mood in Mood.allCases {
            if let id = await service.playlistId(for: mood, serverId: serverId) {
                found.append((mood, id))
            }
        }
        availableMoods = found
    }

    // MARK: - Sections

    private var listenBrainzInvite: some View {
        NavigationLink {
            ListenBrainzSettingsView()
        } label: {
            HStack(spacing: CassetteSpacing.xs) {
                Text(verbatim: "Подключить ListenBrainz и видеть новинки")
                    .multilineTextAlignment(.leading)
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .accessibilityHidden(true)
            }
            .font(.cassetteCellSubtitle)
            .foregroundStyle(.secondary)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, CassetteLayout.discoverEdge)
    }

    @ViewBuilder
    private func freshReleasesSection(vm: DiscoverViewModel) -> some View {
        #if os(iOS)
        FreshReleasesCard(
            releases: vm.freshReleases,
            onSeeAll: { showAllFreshReleases = true }
        )
        #else
        FreshReleasesCard(
            releases: vm.freshReleases,
            onSeeAll: { showAllFreshReleases = true },
            onTap: { release in selectedRelease = release }
        )
        #endif
    }

    private func recentlyPlayedSection(vm: DiscoverViewModel) -> some View {
        #if os(macOS)
        Group {
            if vm.isInitialLoading {
                section(title: "Recently Played") { skeletonScroll() }
            } else if !vm.recentlyPlayed.isEmpty {
                CarouselSection(title: "Recently Played") {
                    ForEach(vm.recentlyPlayed, id: \.id) { album in
                        CarouselAlbumCard(album: album)
                    }
                }
            }
        }
        #else
        Group {
            if vm.isInitialLoading || !vm.recentlyPlayed.isEmpty {
                section(title: "Recently Played") {
                    if vm.isInitialLoading {
                        skeletonScroll()
                    } else {
                        horizontalAlbumScroll(albums: vm.recentlyPlayed)
                    }
                }
            }
        }
        #endif
    }

    private func mostPlayedSection(vm: DiscoverViewModel) -> some View {
        #if os(macOS)
        Group {
            if vm.isInitialLoading {
                section(title: "Most Played") { skeletonScroll() }
            } else if !vm.mostPlayed.isEmpty {
                CarouselSection(title: "Most Played") {
                    ForEach(vm.mostPlayed, id: \.id) { album in
                        CarouselAlbumCard(album: album)
                    }
                }
            }
        }
        #else
        Group {
            if vm.isInitialLoading || !vm.mostPlayed.isEmpty {
                section(title: "Most Played") {
                    if vm.isInitialLoading {
                        skeletonScroll()
                    } else {
                        horizontalAlbumScroll(albums: vm.mostPlayed)
                    }
                }
            }
        }
        #endif
    }

    private var isSmartShuffleActive: Bool { container?.playerState.isSmartShuffleActive == true }

    private var smartShuffleSection: some View {
        Button {
            Task { await SmartShuffleControl.toggle(container) }
        } label: {
            HStack(spacing: CassetteSpacing.s) {
                Image(systemName: isSmartShuffleActive ? "sparkles" : "shuffle.circle.fill")
                    .font(.title2)
                Text(isSmartShuffleActive ? "Exit Smart Shuffle" : "Smart Shuffle")
                    .font(.cassetteCellTitle)
                Spacer(minLength: 0)
                Image(systemName: isSmartShuffleActive ? "stop.fill" : "play.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(CassetteSpacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.cassetteAccent.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: CassetteCornerRadius.standard, style: .continuous))
            .foregroundStyle(.primary)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, CassetteLayout.discoverEdge)
    }

    private var wrappedSection: some View {
        VStack(alignment: .leading, spacing: CassetteSpacing.s) {
            HStack {
                Text("Wrapped")
                    .font(.cassetteSectionTitle)
                Spacer(minLength: 0)
                NavigationLink {
                    WrappedYearlyListView()
                } label: {
                    Text("See all")
                        .font(.cassetteCaption)
                        .foregroundStyle(Color.cassetteAccent)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, CassetteLayout.discoverEdge)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: CassetteSpacing.s) {
                    ForEach(yearlyPlaylists) { playlist in
                        WrappedYearlyCard(playlist: playlist)
                    }
                    if let year = currentYearCardYear {
                        WrappedCurrentYearCard(year: year)
                    }
                    ForEach(currentYearMonths, id: \.month) { item in
                        WrappedRecapMonthCard(period: .month(year: item.year, month: item.month))
                    }
                }
                .padding(.horizontal, CassetteLayout.discoverEdge)
            }
        }
    }

    private var currentYearCardYear: Int? {
        let year = Calendar.current.component(.year, from: Date())
        guard !yearlyPlaylists.contains(where: { $0.year == year }) else { return nil }
        return year
    }

    private var currentYearMonths: [(year: Int, month: Int)] {
        let cal = Calendar.current
        let now = Date()
        let year = cal.component(.year, from: now)
        let currentMonth = cal.component(.month, from: now)
        return (1...currentMonth).reversed().map { (year, $0) }
    }

    private var internetRadioSection: some View {
        VStack(alignment: .leading, spacing: CassetteSpacing.s) {
            HStack {
                Text("Internet Radio")
                    .font(.cassetteSectionTitle)
                Spacer(minLength: 0)
                if !radioStations.isEmpty {
                    NavigationLink {
                        RadioListView()
                    } label: {
                        Text("See all")
                            .font(.cassetteCaption)
                            .foregroundStyle(Color.cassetteAccent)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, CassetteLayout.discoverEdge)

            if radioStations.isEmpty {
                NavigationLink {
                    RadioListView()
                } label: {
                    HStack(spacing: CassetteSpacing.s) {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                            .font(.title2)
                            .foregroundStyle(Color.cassetteAccent)
                        Text("Browse Stations")
                            .font(.cassetteCellTitle)
                            .foregroundStyle(.primary)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(CassetteSpacing.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.cassetteAccent.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: CassetteCornerRadius.standard, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, CassetteLayout.discoverEdge)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: CassetteSpacing.s) {
                        ForEach(radioStations, id: \.id) { station in
                            RadioCard(station: station)
                        }
                    }
                    .padding(.horizontal, CassetteLayout.discoverEdge)
                }
            }
        }
    }

    // MARK: - Helpers

    private func section<Content: View>(title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: CassetteSpacing.s) {
            Text(title)
                .font(.cassetteSectionTitle)
                .padding(.horizontal, CassetteLayout.discoverEdge)
            content()
        }
    }

    private func horizontalAlbumScroll(albums: [AlbumID3]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: CassetteSpacing.s) {
                ForEach(albums, id: \.id) { album in
                    NavigationLink {
                        #if os(macOS)
                        AlbumDetailMacOS(albumId: album.id, albumName: album.name, coverArtId: album.coverArt)
                        #else
                        AlbumDetailView(
                            album: album,
                            initialCoverImage: artworkImageCache.cachedImage(for: album.coverArt ?? album.id)
                        )
                        #endif
                    } label: {
                        AlbumCard(album: album)
                            .task(id: album.id) {
                                await artworkImageCache.load(coverArtId: album.coverArt ?? album.id)
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, CassetteLayout.discoverEdge)
        }
    }

    private func errorBanner(vm: DiscoverViewModel) -> some View {
        VStack(alignment: .leading, spacing: CassetteSpacing.s) {
            HStack(spacing: CassetteSpacing.s) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow) // warning state — not brand accent
                Text("Unable to load Discover")
                    .font(.cassetteCellTitle)
            }
            Button {
                Task { await vm.load(forceRefresh: true) }
            } label: {
                Text("Retry")
                    .font(.cassetteCellTitle)
                    .padding(.horizontal, CassetteSpacing.m)
                    .padding(.vertical, CassetteSpacing.s)
                    .background(Color.cassetteAccent)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: CassetteCornerRadius.standard, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(CassetteSpacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.yellow.opacity(0.12)) // warning state — not brand accent
        .clipShape(RoundedRectangle(cornerRadius: CassetteCornerRadius.standard, style: .continuous))
        .padding(.horizontal, CassetteLayout.discoverEdge)
    }

    private func skeletonScroll() -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: CassetteSpacing.s) {
                ForEach(0..<6, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: CassetteSpacing.xs) {
                        SkeletonBlock(width: 140, height: 140, cornerRadius: CassetteCornerRadius.standard)
                        SkeletonBlock(width: 110, height: 12)
                        SkeletonBlock(width: 80, height: 10)
                    }
                    .frame(width: 140)
                }
            }
            .padding(.horizontal, CassetteLayout.discoverEdge)
        }
        .allowsHitTesting(false)
    }
}
