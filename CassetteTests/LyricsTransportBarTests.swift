import Testing
import Foundation
import SwiftData
import SwiftSonic
@testable import Cassette

private func song(_ id: String) -> DisplayableSong {
    DisplayableSong(from: Song(id: id, title: id))
}

@MainActor
private func playingState(position: TimeInterval = 30) -> PlayerState {
    let state = PlayerState()
    state.currentTrack = song("a")
    state.duration = 200
    state.position = position
    return state
}

/// Перемотка под текстом песни: одно место на одно касание, и только той песне, которую тянули.
@MainActor
@Suite struct LyricsScrubberTests {
    @Test func dragShowsChosenPlaceWithoutSeeking() {
        let state = playingState()
        let scrubber = LyricsScrubber()
        #expect(scrubber.position(in: state) == 30)
        scrubber.begin(in: state)
        scrubber.move(to: 88)
        state.position = 31
        #expect(scrubber.position(in: state) == 88)
        #expect(state.position == 31)
    }

    @Test func releaseSeeksOnceAndHoldsUntilPlayerIsThere() async {
        let state = playingState()
        let scrubber = LyricsScrubber()
        scrubber.begin(in: state)
        scrubber.move(to: 50)
        scrubber.move(to: 88)
        var seeks: [TimeInterval] = []
        await scrubber.release(in: state) { target in
            seeks.append(target)
            // Плеер ещё на старом месте: ползунок назад не прыгает.
            #expect(scrubber.position(in: state) == 88)
            state.position = target
        }
        #expect(seeks == [88])
        state.position = 89
        #expect(scrubber.position(in: state) == 89)
    }

    @Test func songChangedUnderFingerIsNotSeeked() async {
        let state = playingState()
        let scrubber = LyricsScrubber()
        scrubber.begin(in: state)
        scrubber.move(to: 88)
        state.currentTrack = song("b")
        state.position = 0
        #expect(scrubber.position(in: state) == 0)
        var seeks: [TimeInterval] = []
        await scrubber.release(in: state) { seeks.append($0) }
        #expect(seeks.isEmpty)
        state.currentTrack = song("a")
        #expect(scrubber.position(in: state) == 0)
    }

    @Test func finishedSeekKeepsNewerDrag() async {
        let state = playingState()
        let scrubber = LyricsScrubber()
        scrubber.begin(in: state)
        scrubber.move(to: 50)
        await scrubber.release(in: state) { target in
            // Плеер встал, seek ещё не вернулся, а палец уже тянет дальше.
            state.position = target
            scrubber.begin(in: state)
            scrubber.move(to: 120)
        }
        #expect(scrubber.position(in: state) == 120)
    }

    @Test func voiceOverStepsStayInsideSong() {
        let state = playingState(position: 195)
        let scrubber = LyricsScrubber()
        scrubber.step(forward: false, total: 200, in: state)
        #expect(scrubber.position(in: state) == 185)
        scrubber.step(forward: true, total: 200, in: state)
        scrubber.step(forward: true, total: 200, in: state)
        #expect(scrubber.position(in: state) == 200)
    }

    @Test func timeIsSpokenInRussianWords() {
        #expect(LyricsScrubber.spoken(88) == "1 минута 28 секунд")
        #expect(LyricsScrubber.spoken(0) == "0 секунд")
    }
}

/// Строка и прокрутка после перемотки, в том числе на паузе, когда таймер строк стоит.
@MainActor
@Suite struct LyricsSeekLandingTests {
    private func shownModel(position: TimeInterval, firstLineAt: Int = 0) async throws -> (LyricsViewModel, PlayerState, MockPlayerService) {
        let container = try ModelContainer(for: Schema([CachedLyrics.self]),
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let serverId = UUID()
        let list = LyricsList(structuredLyrics: [
            StructuredLyrics(lang: "ru", synced: true,
                             line: (0..<5).map { Line(value: "Строка \($0)", start: firstLineAt + $0 * 1000) })
        ])
        let context = ModelContext(container)
        context.insert(CachedLyrics(songId: "a", serverId: serverId, jsonPayload: try JSONEncoder().encode(list)))
        try context.save()
        let state = playingState(position: position)
        state.playbackState = .paused
        let player = MockPlayerService()
        let model = LyricsViewModel(
            songId: "a", serverId: serverId,
            lyricsService: LyricsService(serverService: MockLyricsServerService(), modelContainer: container),
            playerService: player, playerState: state, resumeDelay: .seconds(60)
        )
        model.setVisible(true)
        await model.load()
        return (model, state, player)
    }

    @Test func openedOnPauseShowsLineOfTheSong() async throws {
        let (model, _, _) = try await shownModel(position: 2.5)
        #expect(model.currentLineIndex == 2)
    }

    @Test func seekOnPauseMovesLineAndReturnsScroll() async throws {
        let (model, state, _) = try await shownModel(position: 0.5)
        model.userStartedScrolling()
        let before = model.recenterRequest
        state.position = 3.5
        model.seekLanded()
        #expect(model.currentLineIndex == 3)
        #expect(model.isUserScrolling == false)
        #expect(model.resumeTask == nil)
        #expect(model.recenterRequest == before + 1)
    }

    /// Вступление до первой строки: текущей строки нет, но прокрутка обязана вернуться к началу.
    @Test func seekOnPauseBeforeTheFirstLineGoesToTheTop() async throws {
        let (model, state, _) = try await shownModel(position: 3.5, firstLineAt: 2000)
        state.position = 0.5
        model.seekLanded()
        #expect(model.currentLineIndex == nil)
        #expect(model.recenterIndex == 0)
        state.position = 4.5
        model.seekLanded()
        #expect(model.recenterIndex == 2)
    }

    @Test func tappedLineSeeksThenRecenters() async throws {
        let (model, _, player) = try await shownModel(position: 0.5)
        model.userStartedScrolling()
        let before = model.recenterRequest
        await model.userTapped(lineIndex: 4)?.value
        #expect(player.seekCalledWith == 4)
        #expect(model.isUserScrolling == false)
        #expect(model.recenterRequest == before + 1)
    }
}
