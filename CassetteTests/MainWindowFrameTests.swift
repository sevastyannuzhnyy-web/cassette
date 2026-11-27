#if os(macOS)
import Testing
import AppKit
@testable import Cassette

/// Главное окно хоста тестов (само приложение): минимум по рейке и своя рамка между запусками.
/// Окно SwiftUI ведёт себя не как голое NSWindow (не пишет рамку по autosave-имени, центрует
/// перед показом), поэтому проверка на нём, а не на окне, собранном в тесте.
@MainActor
@Suite(.serialized) struct MainWindowFrameTests {
    private func mainWindow() throws -> NSWindow {
        RunLoop.main.run(until: .now)
        func hasKeeper(_ view: NSView) -> Bool {
            view is MainWindowFrameAutosave.Keeper || view.subviews.contains(where: hasKeeper)
        }
        return try #require(NSApp.windows.first { $0.isVisible && $0.contentView.map(hasKeeper) == true },
                            "главного окна с MainWindowFrameAutosave нет")
    }

    @Test("Минимум главного окна не ниже рейки с первого кадра, а не 580 экрана загрузки")
    func minimumFollowsRail() throws {
        let window = try mainWindow()
        let rail = RailState.minimumHeight(toggleTop: CassetteRailLayout.toggleTop, isExpanded: false)
            + 2 * CassetteRailLayout.windowInset
        let screen = window.screen?.visibleFrame.height ?? rail
        #expect(window.minSize.height >= min(rail, screen) - 1)
    }

    @Test("Изменённая рамка главного окна сохраняется под своим ключом")
    func savesFrameOnResize() throws {
        let window = try mainWindow()
        let defaults = UserDefaults.standard
        let name = MainWindowFrameAutosave.storageName
        let before = window.frame, saved = defaults.string(forKey: name)
        defer {
            window.setFrame(before, display: false)
            if let saved { defaults.set(saved, forKey: name) } else { defaults.removeObject(forKey: name) }
        }
        var frame = before
        frame.size.height = before.height - 20 >= window.minSize.height ? before.height - 20 : before.height + 20
        frame.origin.y += before.height - frame.height
        window.setFrame(frame, display: false)
        #expect(defaults.string(forKey: name) == window.frameDescriptor)
    }
}
#endif
