// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

#if os(macOS)
import SwiftUI // move(fromOffsets:toOffset:)

/// Геометрия рейки отдельно от вида: тяга края, куда она доедет, как проявляются подписи
/// и куда встанет брошенная обложка. Вид только зовёт это и анимирует.
enum RailState {
    /// `@AppStorage`: раскрыта ли рейка. Переживает перезапуск.
    static let expandedKey = "cassette.railExpanded"

    static var collapsedWidth: CGFloat { CassetteRailLayout.collapsedWidth }
    static var expandedWidth: CGFloat { CassetteRailLayout.expandedWidth }

    static func width(isExpanded: Bool) -> CGFloat {
        isExpanded ? expandedWidth : collapsedWidth
    }

    /// Ширина под курсором: 1:1 между двумя ширинами, за их пределами туго.
    static func dragWidth(startExpanded: Bool, translation: CGFloat) -> CGFloat {
        let raw = width(isExpanded: startExpanded) + translation
        let resistance = CassetteRailLayout.overdragResistance
        if raw < collapsedWidth { return collapsedWidth - (collapsedWidth - raw) * resistance }
        if raw > expandedWidth { return expandedWidth + (raw - expandedWidth) * resistance }
        return raw
    }

    /// Куда доедет рейка, когда тягу отпустили: к ближайшему состоянию. Сдвиг в пару точек —
    /// это клик мимо, состояние не меняется.
    static func settlesExpanded(startExpanded: Bool, translation: CGFloat) -> Bool {
        guard abs(translation) > CassetteRailLayout.dragSlop else { return startExpanded }
        let width = dragWidth(startExpanded: startExpanded, translation: translation)
        return width > (collapsedWidth + expandedWidth) / 2
    }

    /// Подписи проявляются по ходу тяги: невидимы до трети пути, полностью видны к концу.
    static func labelOpacity(width: CGFloat) -> Double {
        let progress = (width - collapsedWidth) / (expandedWidth - collapsedWidth)
        return Double(min(max(progress * 1.6 - 0.5, 0), 1))
    }

    // MARK: - Высота

    /// Запас под выбор библиотеки в подвале раскрытой рейки.
    private static let libraryPickerAllowance: CGFloat = 28

    /// Наименьшая высота колонки рейки, при которой видно всё: кнопка, все разделы, одно
    /// закреплённое и подвал с сервером. Окно ниже этого обрезало бы сервер и сдвигало контент.
    static func minimumHeight(toggleTop: CGFloat, isExpanded: Bool) -> CGFloat {
        typealias L = CassetteRailLayout
        let sections = SidebarSection.allCases
        let groups = Set(sections.map(\.group)).count
        let rows = CGFloat(sections.count) * L.rowHeight
            + CGFloat(max(sections.count - 1, 0)) * L.rowSpacing
            + CGFloat(max(groups - 1, 0)) * L.groupGap
        let separator = L.separatorTop + 1
        let onePin = L.pinsTopPadding + L.pinHeight
        let footer = L.rowHeight + L.rowInset + (isExpanded ? L.rowSpacing + libraryPickerAllowance : 0)
        return toggleTop + L.toggleHeight + L.sectionsTop + rows + separator + onePin + footer
    }

    // MARK: - Закреплённые

    private static var pinPitch: CGFloat { CassetteRailLayout.pinHeight + CassetteRailLayout.pinSpacing }

    /// Место броска по высоте `y` от верха содержимого закреплённых (с учётом прокрутки):
    /// столько строк, сколько их середин выше курсора.
    static func dropIndex(y: CGFloat, count: Int) -> Int {
        let firstMid = CassetteRailLayout.pinsTopPadding + CassetteRailLayout.pinHeight / 2
        let passed = Int(((y - firstMid) / pinPitch).rounded(.up))
        return min(max(passed, 0), count)
    }

    /// Высота линии-места для `index` в той же системе, что `dropIndex`: посередине зазора.
    static func dropLineY(index: Int) -> CGFloat {
        CassetteRailLayout.pinsTopPadding + CGFloat(index) * pinPitch - CassetteRailLayout.pinSpacing / 2
    }

    /// Новый порядок после перестановки: `index` считается в порядке до неё, как у `dropIndex`.
    static func moving<Element>(_ items: [Element], from source: Int, to index: Int) -> [Element] {
        guard items.indices.contains(source) else { return items }
        var result = items
        result.move(fromOffsets: [source], toOffset: min(max(index, 0), items.count))
        return result
    }

    /// Шаг на одну строку для действий «Выше»/«Ниже» (VoiceOver): место для `moving`
    /// или nil, если строка уже с краю.
    static func stepIndex(from source: Int, up: Bool, count: Int) -> Int? {
        guard (0..<count).contains(source) else { return nil }
        if up { return source > 0 ? source - 1 : nil }
        return source < count - 1 ? source + 2 : nil
    }
}
#endif
