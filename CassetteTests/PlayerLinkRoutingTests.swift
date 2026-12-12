import SwiftUI
import Testing
@testable import Cassette

/// «К альбому» и «К исполнителю» из плеера открываются в стеке той вкладки, где стоял человек.
@Suite("Переходы из плеера")
@MainActor
struct PlayerLinkRoutingTests {

    @Test("экран ложится в стек текущей вкладки; вкладка без стека отдаёт его Главной")
    func linkTabIsTheCurrentOne() {
        #expect(MainTabView.linkTab(from: .wave, waveHasStack: true) == .wave)
        #expect(MainTabView.linkTab(from: .search, waveHasStack: true) == .search)
        #expect(MainTabView.linkTab(from: .discover, waveHasStack: true) == .discover)
        #expect(MainTabView.linkTab(from: .home, waveHasStack: true) == .home)
        #expect(MainTabView.linkTab(from: .wave, waveHasStack: false) == .home)
        #expect(MainTabView.linkTab(from: .albums, waveHasStack: true) == .home)
    }

    @Test("двойной тап, пока плеер закрывается: один экран")
    func doubleTapPushesOnce() {
        let artist = HomeDestination.artistById(id: "ar", name: "A", coverArtId: nil)
        var path = NavigationPath()
        var last: MainTabView.PlayerLink?

        MainTabView.push(artist, onto: &path, last: &last)
        MainTabView.push(artist, onto: &path, last: &last)
        #expect(path.count == 1)
    }

    @Test("тот же экран снова после «Назад» или после другого экрана кладётся")
    func sameDestinationAgainAfterStackChanged() {
        let artist = HomeDestination.artistById(id: "ar", name: "A", coverArtId: nil)
        let album = HomeDestination.albumById(id: "al", name: "B", subtitle: "", coverArtId: nil, hasZoomSource: false)
        var path = NavigationPath()
        var last: MainTabView.PlayerLink?

        MainTabView.push(artist, onto: &path, last: &last)
        path.removeLast()
        MainTabView.push(artist, onto: &path, last: &last)
        #expect(path.count == 1)

        path.removeLast()
        path.append(album)
        MainTabView.push(artist, onto: &path, last: &last)
        #expect(path.count == 2)

        MainTabView.push(album, onto: &path, last: &last)
        #expect(path.count == 3)
    }
}
