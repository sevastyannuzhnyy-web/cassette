// Moozig — based on Cassette, music client for Subsonic/OpenSubsonic servers
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

#if os(iOS)
import Foundation
import MediaPlayer
import Testing
import UIKit
@testable import Cassette

// Обложка для экрана блокировки не держит восстановление сессии и старт песни: пока сервер молчал про неё
// 10 секунд, столько же молчали Siri, виджет и кнопка Пункта управления.

/// Сервер, который отвечает за обложку только по команде теста.
private final class SilentCoverServer: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var waiting: [SilentCoverServer] = []
    nonisolated(unsafe) private static var body: Data?

    static func reset() { lock.withLock { waiting = []; body = nil } }

    static func answer(_ data: Data) {
        let pending = lock.withLock {
            body = data
            defer { waiting = [] }
            return waiting
        }
        pending.forEach { $0.send(data) }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let ready = Self.lock.withLock {
            if Self.body == nil { Self.waiting.append(self) }
            return Self.body
        }
        if let ready { send(ready) }
    }

    private func send(_ data: Data) {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}

@Suite("Обложка на экране блокировки", .serialized)
struct NowPlayingArtworkTests {

    private func makeService() throws -> (AppContainer, NowPlayingService) {
        SilentCoverServer.reset()
        let container = try AppContainer(inMemory: true)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SilentCoverServer.self]
        let service = NowPlayingService(playerService: container.playerService, artworkImageCache: container.artworkImageCache,
                                        artworkLoader: ArtworkLoader(config: config))
        return (container, service)
    }

    private func snapshot(_ id: String, isLiveStream: Bool = false) -> NowPlayingSnapshot {
        NowPlayingSnapshot(title: id, artist: nil, album: nil, duration: 300, position: 0, playbackRate: 0,
                           artworkURL: isLiveStream ? nil : URL(string: "https://cover.invalid/\(id)"), artworkHeaders: [:],
                           coverArtId: nil, isLiveStream: isLiveStream, radioStationName: nil, songId: isLiveStream ? nil : id)
    }

    private var cover: Data {
        UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).pngData { $0.fill(CGRect(x: 0, y: 0, width: 4, height: 4)) }
    }

    @Test("Сервер молчит про обложку: песня уже на экране блокировки, обложка приходит потом", .timeLimit(.minutes(1)))
    func silentCoverDoesNotHoldTheSong() async throws {
        let (container, service) = try makeService()

        await service.update(with: snapshot("s1"))
        var info = try #require(MPNowPlayingInfoCenter.default().nowPlayingInfo)
        #expect(info[MPMediaItemPropertyTitle] as? String == "s1")
        #expect(info[MPMediaItemPropertyArtwork] == nil)

        SilentCoverServer.answer(cover)
        await service.artworkTask?.value
        info = try #require(MPNowPlayingInfoCenter.default().nowPlayingInfo)
        #expect(info[MPMediaItemPropertyArtwork] != nil)
        await service.stop()
        withExtendedLifetime(container) {}
    }

    @Test("Включили радио, пока обложка песни в пути: на радио она не ложится", .timeLimit(.minutes(1)))
    func lateCoverDoesNotLandOnRadio() async throws {
        let (container, service) = try makeService()

        await service.update(with: snapshot("s1"))
        await service.update(with: snapshot("FIP", isLiveStream: true))
        SilentCoverServer.answer(cover)
        await service.artworkTask?.value

        let info = try #require(MPNowPlayingInfoCenter.default().nowPlayingInfo)
        #expect(info[MPMediaItemPropertyTitle] as? String == "FIP")
        #expect(info[MPMediaItemPropertyArtwork] == nil)
        await service.stop()
        withExtendedLifetime(container) {}
    }
}
#endif
