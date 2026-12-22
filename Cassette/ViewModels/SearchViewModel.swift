// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation
import SwiftSonic

@Observable
@MainActor
final class SearchViewModel {
    /// Quiet period between the last keystroke and the actual server request.
    /// SearchView's `.task(id: query)` cancels the previous call on every change,
    /// so only the final query survives this delay.
    nonisolated static let searchDebounce: Duration = .milliseconds(300)

    /// What the screen shows for a non-empty query.
    enum Display: Equatable {
        /// Debounce before the first request: nothing yet.
        case idle
        /// Answered from downloads instead of the server.
        case offline
        /// First request in flight, nothing to keep on screen: the large spinner.
        case loading
        case failed
        case empty
        /// `refreshing`: a newer query is in flight; the previous results stay, dimmed, under a small spinner.
        case results(refreshing: Bool)
    }

    var searchResults: SearchResult3?
    var isSearching = false
    var searchError: UserFacingError?
    /// True when the query was answered from downloads instead of the server. The view swaps in the
    /// local results section on this flag — it deliberately does NOT read ServerState itself, because
    /// any extra observation in SearchView's body re-triggers the navigation bug documented there.
    var isOffline = false

    var display: Display {
        if isOffline { return .offline }
        if searchError != nil { return .failed }
        if let layout, !layout.isEmpty { return .results(refreshing: isSearching) }
        if isSearching { return .loading }
        return searchResults == nil ? .idle : .empty
    }

    /// What the results on screen look like. Built from the query they answered, not the one being typed.
    var layout: SearchLayout? {
        searchResults.map {
            SearchLayout(
                query: resultsQuery,
                songs: $0.song ?? [],
                albums: $0.album ?? [],
                artists: Self.visibleArtists(in: $0),
                playlists: SearchLayout.matching(playlists, query: resultsQuery)
            )
        }
    }

    private(set) var resultsQuery = ""
    /// The server has no playlist search: the whole list is fetched once per search and matched here.
    private var playlists: [Playlist] = []
    private(set) var playlistsTask: Task<Void, Never>?

    private let libraryService: any LibraryServiceProtocol
    private let serverState: ServerState
    private let debounce: Duration
    /// Bumped by every call: a reply to an older call (a retry is not cancelled by `.task(id:)`) is dropped.
    private var generation = 0

    init(libraryService: any LibraryServiceProtocol, serverState: ServerState, debounce: Duration = searchDebounce) {
        self.libraryService = libraryService
        self.serverState = serverState
        self.debounce = debounce
    }

    func search(query: String) async {
        generation += 1
        let call = generation
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            // Cleared query: drop stale state immediately — no request, no debounce wait.
            playlistsTask = nil
            searchResults = nil
            searchError = nil
            isSearching = false
            isOffline = false
            return
        }
        guard serverState.isOnline else {
            // No point debouncing a request we won't make; the view searches downloads instead.
            searchResults = nil
            searchError = nil
            isSearching = false
            isOffline = true
            return
        }
        isOffline = false
        do {
            try await Task.sleep(for: debounce)
            guard call == generation else { return }
            // Spinner reflects the actual in-flight request, not the debounce wait.
            isSearching = true
            searchError = nil
            if playlistsTask == nil { loadPlaylists() }
            defer { if call == generation { isSearching = false } }
            let results = try await libraryService.search(trimmed)
            // Superseded between response and assignment — let the newer query win.
            try Task.checkCancellation()
            guard call == generation else { return }
            resultsQuery = trimmed
            searchResults = results
        } catch where Self.isCancellation(error) {
            // Superseded by a newer query — not a user-facing error.
        } catch {
            guard call == generation else { return }
            // Results of an older query would come back under the retry's spinner as if they answered it.
            searchResults = nil
            searchError = UserFacingError.from(error)
        }
    }

    /// Never holds up the results: a late or failed answer only adds or leaves out the playlists section.
    func loadPlaylists() {
        playlistsTask = Task {
            guard let loaded = try? await libraryService.playlists() else { return }
            playlists = loaded
        }
    }

    /// Artists without albums are hidden: nothing to open.
    static func visibleArtists(in results: SearchResult3) -> [ArtistID3] {
        (results.artist ?? []).filter { ($0.albumCount ?? 0) > 0 }
    }

    /// True for task cancellation or a cancelled in-flight request — whether the
    /// URLError -999 surfaces raw or wrapped in `SwiftSonicError.network`.
    private static func isCancellation(_ error: any Error) -> Bool {
        if error is CancellationError { return true }
        if let urlError = error as? URLError, urlError.code == .cancelled { return true }
        if let sse = error as? SwiftSonicError, case .network(let urlError) = sse, urlError.code == .cancelled { return true }
        return false
    }
}
