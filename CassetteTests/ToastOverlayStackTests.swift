import Foundation
import Testing
@testable import Cassette

@Suite("Toast overlay stack")
@MainActor
struct ToastOverlayStackTests {
    @Test("тост рисует один оверлей, верхний: лист поверх корня, после его закрытия снова корень")
    func topOverlayOnly() {
        let toasts = ToastService()
        let root = UUID(), sheet = UUID()
        toasts.attachOverlay(root)
        toasts.attachOverlay(sheet)
        #expect(toasts.overlays.last == sheet)

        // Повторное появление не дублирует оверлей.
        toasts.attachOverlay(sheet)
        #expect(toasts.overlays == [root, sheet])

        toasts.detachOverlay(sheet)
        #expect(toasts.overlays.last == root)
        toasts.detachOverlay(root)
        #expect(toasts.overlays.isEmpty)
    }
}
