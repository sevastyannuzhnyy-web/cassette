// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

#if os(macOS)
import Testing
import Foundation
@testable import Cassette

@MainActor
@Suite("RailState — тяга края, доводка, бросок")
struct RailStateTests {
    private let closed = CassetteRailLayout.collapsedWidth
    private let open = CassetteRailLayout.expandedWidth
    private var middle: CGFloat { (closed + open) / 2 }

    @Test("Между двумя ширинами рейка идёт за курсором 1:1")
    func dragFollowsCursorInside() {
        #expect(RailState.dragWidth(startExpanded: false, translation: 50) == closed + 50)
        #expect(RailState.dragWidth(startExpanded: true, translation: -50) == open - 50)
    }

    @Test("За пределами тянется туго и не перескакивает границу назад")
    func dragResistsOutside() {
        let resistance = CassetteRailLayout.overdragResistance
        #expect(RailState.dragWidth(startExpanded: true, translation: 100) == open + 100 * resistance)
        #expect(RailState.dragWidth(startExpanded: false, translation: -100) == closed - 100 * resistance)
        #expect(RailState.dragWidth(startExpanded: true, translation: 100) < open + 100)
    }

    @Test("Отпустил — доезжает до ближайшего состояния")
    func settlesToNearest() {
        let past = middle - closed + 1
        #expect(RailState.settlesExpanded(startExpanded: false, translation: past))
        #expect(!RailState.settlesExpanded(startExpanded: false, translation: past - 2))
        #expect(!RailState.settlesExpanded(startExpanded: true, translation: -(open - middle) - 1))
        #expect(RailState.settlesExpanded(startExpanded: true, translation: -(open - middle) + 1))
        // Перетянул далеко за край — всё равно ближайшее, без перелёта в противоположное.
        #expect(RailState.settlesExpanded(startExpanded: false, translation: 2000))
        #expect(!RailState.settlesExpanded(startExpanded: true, translation: -2000))
    }

    @Test("Сдвиг в пару точек — это клик, состояние не меняется")
    func slopKeepsState() {
        let slop = CassetteRailLayout.dragSlop
        #expect(RailState.settlesExpanded(startExpanded: true, translation: -slop) == true)
        #expect(RailState.settlesExpanded(startExpanded: false, translation: slop) == false)
    }

    @Test("Подписи невидимы в свёрнутой и полностью видны в раскрытой")
    func labelOpacityFollowsWidth() {
        #expect(RailState.labelOpacity(width: closed) == 0)
        #expect(RailState.labelOpacity(width: open) == 1)
        #expect(RailState.labelOpacity(width: closed + (open - closed) * 0.25) == 0)
        let mid = RailState.labelOpacity(width: middle)
        #expect(mid > 0 && mid < 1)
        #expect(RailState.labelOpacity(width: open + 40) == 1)
    }

    @Test("Место броска: по серединам строк, в пределах списка")
    func dropIndexByRowMidpoints() {
        let top = CassetteRailLayout.pinsTopPadding
        let pitch = CassetteRailLayout.pinHeight + CassetteRailLayout.pinSpacing
        let half = CassetteRailLayout.pinHeight / 2
        #expect(RailState.dropIndex(y: -100, count: 3) == 0)
        #expect(RailState.dropIndex(y: top + half - 1, count: 3) == 0)
        #expect(RailState.dropIndex(y: top + half + 1, count: 3) == 1)
        #expect(RailState.dropIndex(y: top + pitch + half + 1, count: 3) == 2)
        #expect(RailState.dropIndex(y: 10_000, count: 3) == 3)
        #expect(RailState.dropIndex(y: 10_000, count: 0) == 0)
    }

    @Test("Линия-место стоит между строками, у которых встанет брошенное")
    func dropLineBetweenRows() {
        let top = CassetteRailLayout.pinsTopPadding
        let pitch = CassetteRailLayout.pinHeight + CassetteRailLayout.pinSpacing
        #expect(RailState.dropLineY(index: 0) < top)
        let line = RailState.dropLineY(index: 2)
        #expect(line > top + pitch + CassetteRailLayout.pinHeight - 1)
        #expect(line < top + 2 * pitch)
    }

    @Test("Перестановка считает место в порядке до неё")
    func movingUsesPreMoveIndex() {
        let items = ["a", "b", "c", "d"]
        #expect(RailState.moving(items, from: 0, to: 2) == ["b", "a", "c", "d"])
        #expect(RailState.moving(items, from: 3, to: 0) == ["d", "a", "b", "c"])
        #expect(RailState.moving(items, from: 1, to: 4) == ["a", "c", "d", "b"])
        #expect(RailState.moving(items, from: 1, to: 1) == items)
        #expect(RailState.moving(items, from: 9, to: 0) == items)
    }

    @Test("Минимальная высота рейки вмещает кнопку, все разделы, одно закреплённое и сервер")
    func minimumHeightFitsEverything() {
        let collapsed = RailState.minimumHeight(toggleTop: 44, isExpanded: false)
        // 44 + 32 + 6 + (11 × 44 + 10 × 4 + 2 × 14) + 13 + 56 + 55
        #expect(collapsed == 758)
        #expect(RailState.minimumHeight(toggleTop: 44, isExpanded: true) > collapsed)
    }

    @Test("«Выше» и «Ниже» двигают закреплённое на одну строку, у края действия нет")
    func stepMovesOneRow() {
        let items = ["a", "b", "c"]
        func step(_ source: Int, up: Bool) -> [String]? {
            RailState.stepIndex(from: source, up: up, count: items.count).map {
                RailState.moving(items, from: source, to: $0)
            }
        }
        #expect(step(1, up: true) == ["b", "a", "c"])
        #expect(step(1, up: false) == ["a", "c", "b"])
        #expect(step(0, up: true) == nil)
        #expect(step(2, up: false) == nil)
        #expect(RailState.stepIndex(from: 5, up: true, count: 3) == nil)
    }
}

@MainActor
@Suite("RailModel — раскрытие и тяга", .serialized)
struct RailModelTests {
    private func makeDefaults() -> UserDefaults {
        let name = "RailModelTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test("Раскрытие переживает перезапуск")
    func expansionPersists() {
        let defaults = makeDefaults()
        let model = RailModel(defaults: defaults)
        #expect(!model.isExpanded)
        model.toggle()
        let relaunched = RailModel(defaults: defaults)
        #expect(relaunched.isExpanded)
        #expect(relaunched.width == CassetteRailLayout.expandedWidth)
        #expect(relaunched.labelOpacity == 1)
    }

    @Test("Тяга края: ширина за курсором, отпустил — ближайшее")
    func edgeDragSettles() {
        let model = RailModel(defaults: makeDefaults())
        model.edgeDragChanged(translation: 120)
        #expect(model.isDraggingEdge)
        #expect(model.width == CassetteRailLayout.collapsedWidth + 120)
        model.edgeDragEnded(translation: 120)
        #expect(!model.isDraggingEdge)
        #expect(model.isExpanded)
    }

    @Test("Esc посреди тяги возвращает как было и глушит остаток жеста")
    func escapeCancelsDrag() {
        let model = RailModel(defaults: makeDefaults())
        model.edgeDragChanged(translation: 150)
        model.cancelEdgeDrag()
        #expect(!model.isDraggingEdge)
        model.edgeDragChanged(translation: 160)
        #expect(!model.isDraggingEdge)
        model.edgeDragEnded(translation: 160)
        #expect(!model.isExpanded)
        // Следующая тяга начинается с чистого листа.
        model.edgeDragChanged(translation: 150)
        model.edgeDragEnded(translation: 150)
        #expect(model.isExpanded)
    }
}
#endif
