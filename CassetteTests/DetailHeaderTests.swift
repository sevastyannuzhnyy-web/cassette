// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation
import SwiftSonic
import SwiftUI
import Testing
@testable import Cassette

@MainActor
private func song(_ id: String, album: String? = nil, artist: String? = nil, seconds: Int = 200) -> DisplayableSong {
    DisplayableSong(from: Song(id: id, title: id, duration: seconds, albumId: album, artistId: artist))
}

@MainActor
@Suite struct DetailHeaderTests {
    // MARK: Threshold

    @Test("The bar takes the title once its bottom reaches the bar's")
    func collapsesAtTheBar() {
        func collapsed(_ offset: CGFloat) -> Bool {
            DetailHeaderScroll.isCollapsed(titleBottom: 500, barBottom: 100, offset: offset, was: false)
        }
        #expect(!collapsed(0))
        #expect(!collapsed(399))
        #expect(collapsed(400))
        #expect(collapsed(2000))
    }

    @Test("A finger trembling on the edge does not make the bar blink")
    func edgeDoesNotFlicker() {
        let scroll = DetailHeaderScroll()
        scroll.title = CGRect(x: 0, y: 460, width: 100, height: 40)
        scroll.barBottom = 100
        var changes = 0, was = scroll.isCollapsed
        for offset: CGFloat in [398, 400, 399, 401, 397, 400, 395, 402] {
            scroll.offset = offset
            if scroll.isCollapsed != was { changes += 1; was = scroll.isCollapsed }
        }
        #expect(changes == 1)
        #expect(scroll.isCollapsed)
        scroll.offset = 380
        #expect(!scroll.isCollapsed)
    }

    @Test("Only a list that ends with the title halfway under the bar gets more room")
    func roomForAShortList() {
        func room(_ end: CGFloat) -> CGFloat { DetailHeaderScroll.room(title: 400...460, barBottom: 100, end: end) }
        #expect(room(0) == 0 && room(300) == 0)
        #expect(room(301) == 59 && room(359.5) == 1)
        #expect(room(360) == 0 && room(5000) == 0)
    }

    @Test("Until the title is measured the bar stays as it is")
    func unmeasuredStaysOpen() {
        let scroll = DetailHeaderScroll()
        scroll.barBottom = 100
        scroll.offset = 5000
        #expect(!scroll.isCollapsed)
    }

    @Test("A download blocks the start, not the pause of what plays")
    func downloadKeepsPause() {
        #expect(DetailPlayStatus.stopped.isBlocked(startDisabled: true))
        #expect(!DetailPlayStatus.playing.isBlocked(startDisabled: true))
        #expect(!DetailPlayStatus.paused.isBlocked(startDisabled: true))
        #expect(!DetailPlayStatus.stopped.isBlocked(startDisabled: false))
    }

    // MARK: Whose music plays

    @Test("Album: the song on is from it")
    func albumSource() {
        let source = DetailPlaySource.album(id: "al")
        let own = song("1", album: "al"), other = song("2", album: "other")
        #expect(source.isOn(current: own, queue: [own]))
        #expect(source.isOn(current: own, queue: [own, own, other]))
        #expect(!source.isOn(current: other, queue: [own, own, other]))
        // A playlist passes by one of its songs.
        #expect(!source.isOn(current: own, queue: [own, other, other]))
        #expect(!source.isOn(current: song("1"), queue: [song("1")]))
    }

    @Test("Playlist: the whole list is in the queue, shuffled or with songs added")
    func playlistSource() {
        let source = DetailPlaySource.playlist(songIds: ["1", "2", "3"])
        #expect(source.isOn(current: song("1"), queue: ["3", "1", "x", "2"].map { song($0) }))
        // One of its songs played from an album.
        #expect(!source.isOn(current: song("1"), queue: ["1", "x"].map { song($0) }))
        // The added song is on, not the playlist's.
        #expect(!source.isOn(current: song("x"), queue: ["1", "2", "3", "x"].map { song($0) }))
        #expect(!DetailPlaySource.playlist(songIds: []).isOn(current: song("1"), queue: [song("1")]))
    }

    @Test("Artist: most of the queue is theirs, guests on their album included")
    func artistSource() {
        let source = DetailPlaySource.artist(id: "ar", albumIds: ["al"])
        let own = song("1", artist: "ar"), guest = song("2", album: "al", artist: "g"), other = song("3", album: "b", artist: "b")
        #expect(source.isOn(current: guest, queue: [own, guest, other]))
        #expect(!source.isOn(current: other, queue: [own, guest, other]))
        #expect(!source.isOn(current: own, queue: [own, other, other]))
    }

    @Test("The button follows the player only while this very album is on")
    func playStatus() {
        let player = PlayerState()
        let source = DetailPlaySource.album(id: "al")
        #expect(DetailPlayStatus.of(source, in: player) == .stopped)
        player.currentTrack = song("1", album: "al")
        player.queue = [song("1", album: "al")]
        player.isPlaybackAvailable = true
        for (state, expected) in [(PlaybackState.playing, DetailPlayStatus.playing), (.paused, .paused), (.loading, .loading), (.idle, .stopped)] {
            player.playbackState = state
            #expect(DetailPlayStatus.of(source, in: player) == expected)
            #expect(DetailPlayStatus.of(.album(id: "other"), in: player) == .stopped)
            #expect(DetailPlayStatus.of(source, in: player, isWave: true) == .stopped)
        }
        player.playbackState = .paused
        player.isPlaybackAvailable = false
        #expect(DetailPlayStatus.of(source, in: player) == .stopped)
    }

    // MARK: Playlist caption

    @Test("The playlist caption counts songs and adds the length once there is one")
    func playlistSummary() {
        let songs = (1...12).map { song("\($0)", seconds: 260) }
        let summary = PlaylistDetailView.summary(of: songs)
        #expect(summary.contains("12"))
        #expect(summary.hasSuffix(" · \(TimeInterval(3120).wrappedCompactLabel())"))
        #expect(!PlaylistDetailView.summary(of: [song("1", seconds: 0)]).contains("·"))
    }

    // MARK: On a screen

    #if os(iOS)
    @Test("Scrolled in a real navigation bar: the title goes in and comes back", arguments: [320, 402] as [CGFloat])
    func scrollsInNavigationStack(width: CGFloat) throws {
        try show(rows: 40, width: width) { window, list, scroll in
            #expect(scroll.barBottom > 0)
            #expect(!scroll.title.isNull)
            #expect(!scroll.isCollapsed && scroll.room == 0)

            let edge = scroll.title.maxY - scroll.barBottom
            list.setContentOffset(CGPoint(x: 0, y: edge - 4), animated: false)
            settle(window)
            #expect(!scroll.isCollapsed)
            list.setContentOffset(CGPoint(x: 0, y: edge + 4), animated: false)
            settle(window)
            #expect(scroll.isCollapsed)
            list.setContentOffset(.zero, animated: false)
            settle(window)
            #expect(!scroll.isCollapsed)
        }
    }

    @Test("A list too short to hide its title scrolls to the collapsed bar", arguments: [false, true], [0, 80] as [CGFloat])
    func shortListReachesTheBar(isList: Bool, margin: CGFloat) throws {
        try show(rows: margin == 0 ? 9 : 7, isList: isList, margin: margin) { window, list, scroll in
            var end: CGFloat { list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.height }
            // A lazy stack knows its height only after its last rows were on screen.
            for _ in 0..<3 {
                list.setContentOffset(CGPoint(x: 0, y: end), animated: false)
                settle(window)
            }
            #expect(scroll.room > 0)
            #expect(abs(end - (scroll.title.maxY - scroll.barBottom)) <= 1)
            #expect(scroll.isCollapsed)
        }
        try show(rows: 2, isList: isList, margin: margin) { _, _, scroll in #expect(scroll.room == 0) }
    }

    private func show(
        rows: Int, isList: Bool = false, margin: CGFloat = 0, width: CGFloat = 402,
        check: (UIWindow, UIScrollView, DetailHeaderScroll) throws -> Void
    ) throws {
        let scroll = DetailHeaderScroll()
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: width, height: 700)
        window.rootViewController = UIHostingController(rootView: HeaderScreen(scroll: scroll, rows: rows, isList: isList, margin: margin))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        settle(window)
        try check(window, try #require(find(UIScrollView.self, in: window)), scroll)
    }

    private func settle(_ window: UIWindow) {
        for _ in 0..<5 {
            window.layoutIfNeeded()
            RunLoop.main.run(until: .now)
        }
    }

    private func find<V: UIView>(_ type: V.Type, in view: UIView) -> V? {
        (view as? V) ?? view.subviews.lazy.compactMap { find(type, in: $0) }.first
    }

    private struct HeaderScreen: View {
        let scroll: DetailHeaderScroll
        let rows: Int
        let isList: Bool
        let margin: CGFloat

        private var content: some View {
            Group {
                VStack(spacing: 0) {
                    Color.gray.frame(height: 300)
                    Text(verbatim: "Название").frame(height: 100).detailHeaderTitle(scroll)
                    Color.gray.frame(height: 60)
                }
                .detailHeaderHero()
                ForEach(0..<rows, id: \.self) { Text(verbatim: "\($0)").frame(height: 50) }
            }
            .listRowInsets(EdgeInsets())
        }

        var body: some View {
            NavigationStack {
                Group {
                    if isList {
                        List { content }.listStyle(.plain)
                    } else {
                        ScrollView { LazyVStack(spacing: 0) { content } }
                    }
                }
                .detailHeaderTracking(scroll)
                .bottomScrollMargin(margin, header: scroll)
                .ignoresSafeArea(.container, edges: .top)
                .detailHeaderBackdrop(scroll, isCollapsed: scroll.isCollapsed, color: .black)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    DetailHeaderToolbar(
                        isCollapsed: scroll.isCollapsed, title: "Название", subtitle: "Исполнитель",
                        theme: PlaylistTheme(dominantColor: .black),
                        play: DetailHeaderPlay(source: .album(id: "al"), isDisabled: false, isStarting: false, start: {})
                    ) { Image(systemName: "star") }
                }
            }
        }
    }
    #endif
}
