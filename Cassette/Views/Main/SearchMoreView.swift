import SwiftUI
import SwiftData
import SwiftSonic

/// Полный список песен или альбомов запроса: открывается из результатов поиска, догружается при прокрутке.
struct SearchMoreView: View {
    let target: SearchMoreTarget

    @Environment(\.appContainer) private var container
    @Query private var allFavorites: [FavoriteRecord]
    @State private var viewModel: SearchMoreViewModel?
    @State private var songToAddToPlaylist: DisplayableSong?

    var body: some View {
        List {
            if let viewModel {
                rows(viewModel)
                footer(viewModel)
            }
        }
        .listStyle(.plain)
        .miniPlayerBottomMargin()
        .navigationTitle(target.kind == .songs ? "Songs" : "Albums")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .sheet(item: $songToAddToPlaylist) { AddToPlaylistSheet(song: $0) }
        .onAppear {
            guard viewModel == nil, let container else { return }
            viewModel = SearchMoreViewModel(target: target, libraryService: container.libraryService)
        }
        .cassetteContentWidth()
    }

    @ViewBuilder
    private func rows(_ viewModel: SearchMoreViewModel) -> some View {
        let favorites = Set(allFavorites.map(\.id))
        ForEach(Array(viewModel.songs.enumerated()), id: \.element.id) { index, song in
            SongRow(
                song: song,
                index: index + 1,
                showCoverArt: true,
                isFavorite: favorites.contains("song:\(song.id)"),
                onAddToPlaylist: { songToAddToPlaylist = $0 }
            )
            .contentShape(Rectangle())
            .onTapGesture { Task { await container?.waveModel.play(song: song) } }
        }
        ForEach(viewModel.albums) { album in
            NavigationLink(value: album) {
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

    @ViewBuilder
    private func footer(_ viewModel: SearchMoreViewModel) -> some View {
        if let error = viewModel.error {
            EmptyStateView(
                systemImage: "exclamationmark.triangle",
                title: "Search Unavailable",
                subtitle: LocalizedStringKey(error.localizedDescription),
                action: error.retryAction { Task { await viewModel.loadNext() } }
            )
            .listRowSeparator(.hidden)
        } else if !viewModel.isComplete {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, CassetteSpacing.m)
                .listRowSeparator(.hidden)
                // Новый id на каждую страницу: строка, оставшаяся на экране, просит следующую.
                .id(viewModel.songs.count + viewModel.albums.count)
                .task { await viewModel.loadNext() }
        }
    }
}
