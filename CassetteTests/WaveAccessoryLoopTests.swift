#if os(iOS)
import Testing
import SwiftUI
import SwiftData
import UIKit
@testable import Cassette

/// Вкладка Волны на iPhone с плашкой «Курс»: первая раскладка должна сойтись, а не зациклиться.
@MainActor
@Suite struct WaveAccessoryLoopTests {
    @Test("MainTabView на Волне с пустой очередью: раскладка сходится")
    func idleWaveTabSettles() throws {
        let container = try AppContainer(inMemory: true)
        let root = MainTabView()
            .environment(\.appContainer, container)
            .environment(container.dominantColorExtractor)
            .environment(container.artworkImageCache)
            .modelContainer(container.modelContainer)
            .environment(container.toastService)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: root)
        window.rootViewController = host
        // Петля в раскладке не возвращает управление: сторож роняет процесс с понятной строкой.
        let done = Flag()
        DispatchQueue.global().asyncAfter(deadline: .now() + 10) {
            if !done.value { print("WaveAccessoryLoopTests: раскладка вкладки Волны не сошлась за 10 с"); abort() }
        }
        window.makeKeyAndVisible()
        for _ in 0..<5 {
            host.view.setNeedsLayout()
            window.layoutIfNeeded()
            RunLoop.main.run(until: .now)
        }
        done.value = true
        window.isHidden = true
    }

    final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var raw = false
        var value: Bool {
            get { lock.withLock { raw } }
            set { lock.withLock { raw = newValue } }
        }
    }
}
#endif
