import Foundation
import Testing
@testable import Cassette

/// Песня из поиска: играет она одна, дальше волна от неё (WaveModel.play(song:)).
@Suite("Wave model — песня из поиска")
@MainActor
struct WaveModelSongTests {

    private struct Harness {
        let model: WaveModel
        let player: WaveFakePlayer
        let server: WaveServerStub
        let toast: ToastService
    }

    private func makeHarness() -> Harness {
        let server = WaveServerStub()
        let transport = WaveStubTransport { try await server.handle($0) }
        let client = WaveClient(transport: transport, cacheDirectory: nil, endpoint: { WaveAPIFixtures.endpoint })
        let player = WaveFakePlayer()
        let toast = ToastService()
        let model = WaveModel(client: client, playerService: player, favoritesService: WaveFakeFavorites(),
                              toastService: toast, dislikeUndoWindow: .seconds(3600), recoveryInterval: 10)
        player.observer = model
        return Harness(model: model, player: player, server: server, toast: toast)
    }

    private func settle(_ h: Harness) async {
        h.model.playerStateDidChange()
        await h.model.eventTask?.value
        await h.model.tailTask?.value
    }

    /// Песня, как её отдаёт поиск: с исполнителем и альбомом.
    private let found = DisplayableSong(
        id: "t20", title: "Out Of Control", artist: "The Chemical Brothers", albumId: "al-20",
        albumName: "Surrender", artistId: "ar-20", genre: nil, duration: 200, trackNumber: 1,
        isDownloaded: false, coverArtId: "al-20", audioFormat: nil, replayGainTrackGain: nil,
        replayGainTrackPeak: nil, replayGainAlbumGain: nil, replayGainAlbumPeak: nil,
        replayGainBaseGain: nil, replayGainFallbackGain: nil
    )

    @Test("тап в онлайн-поиске: играет одна эта песня, /seed от неё, дальше очередь волны")
    func playsSongAloneAndSeeds() async {
        let h = makeHarness()
        await h.model.play(song: found)
        await settle(h)

        #expect(h.player.playCalls.first == ["t20"])
        #expect(h.player.state.currentTrack?.id == "t20")
        #expect(h.server.events.contains("seed:t20"))
        #expect(h.model.isPlayingWave)
        #expect(h.model.phase == .ready)
        #expect(h.player.upcomingIds == Array(h.server.queueIds.dropFirst()))
    }

    @Test("/seed медленный: песня играет до ответа, плашка «от «…»» сразу")
    func playsBeforeSeedReply() async {
        let h = makeHarness()
        let gate = h.server.gate("seed")
        // Без /seed gate отметится после play: сломанный код падает на проверках, а не виснет.
        let play = Task {
            await h.model.play(song: found)
            await gate.pass()
        }
        await gate.arrived()

        #expect(h.player.state.currentTrack?.id == "t20")
        #expect(h.model.pendingCourse?.label == "от «Out Of Control»")

        gate.open()
        await play.value
    }

    @Test("/seed упал посреди волны: песня играет, волна не в ошибке, тост")
    func seedFailureKeepsSongPlaying() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        h.server.setOffline(true)

        await h.model.play(song: found)

        #expect(h.player.state.currentTrack?.id == "t20")
        #expect(h.player.playCalls.last == ["t20"])
        #expect(h.model.phase == .ready)
        #expect(h.toast.current != nil)
    }

    @Test("волны ещё нет и /seed упал: песня играет одна, волна вышла без ошибки, тост инфо")
    func seedFailureWithoutWavePlaysAlone() async {
        let h = makeHarness()
        h.server.setOffline(true)

        await h.model.play(song: found)
        await settle(h)

        #expect(h.player.state.currentTrack?.id == "t20")
        #expect(h.player.state.playbackState == .playing)
        #expect(h.player.playCalls == [["t20"]])
        #expect(!h.model.isPlayingWave)
        #expect(h.model.phase == .idle)
        #expect(h.model.pendingCourse == nil)
        #expect(h.player.wavePlayingCalls.last == false)
        #expect(h.toast.current?.message == "Волна не ответила · играет одна песня")
        #expect(h.toast.current?.style == .info)
    }

    @Test("волны ещё нет и пароль отвергнут: путь пароля как был, волна в ошибке")
    func seedUnauthorizedWithoutWaveFails() async {
        let h = makeHarness()
        h.server.setFailure(.init(status: 401))

        await h.model.play(song: found)

        #expect(h.model.phase == .failed(WaveModel.authFailedMessage))
    }
}
