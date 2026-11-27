// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

#if os(macOS)
import AppKit
import SwiftUI

/// Раскрыта ли рейка и какой она ширины прямо сейчас. Одна точка для кнопки, ⌃⌘S и тяги края,
/// чтобы все три вели себя одинаково и одинаково запоминались.
@Observable
final class RailModel {
    private(set) var isExpanded: Bool
    /// Ширина под курсором, пока тянут край; nil — рейка стоит в одном из двух состояний.
    private(set) var dragWidth: CGFloat?
    /// Подписи живут своей кривой: при раскрытии проявляются чуть позже ширины, при сворачивании гаснут раньше.
    private(set) var labelOpacity: Double

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var dragStartExpanded: Bool?
    @ObservationIgnored private var dragCancelled = false
    @ObservationIgnored private var escapeMonitor: Any?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let expanded = defaults.bool(forKey: RailState.expandedKey)
        isExpanded = expanded
        labelOpacity = expanded ? 1 : 0
    }

    var width: CGFloat { dragWidth ?? RailState.width(isExpanded: isExpanded) }
    var isDraggingEdge: Bool { dragWidth != nil }

    func toggle() { setExpanded(!isExpanded) }

    func setExpanded(_ expanded: Bool) {
        withAnimation(Self.widthAnimation) {
            dragWidth = nil
            isExpanded = expanded
        }
        withAnimation(Self.labelAnimation(expanding: expanded)) {
            labelOpacity = expanded ? 1 : 0
        }
        // Тот же ключ читает @AppStorage в меню View: подпись пункта следует за рейкой.
        defaults.set(expanded, forKey: RailState.expandedKey)
    }

    // MARK: - Тяга края

    func edgeDragChanged(translation: CGFloat) {
        if dragStartExpanded == nil {
            dragStartExpanded = isExpanded
            dragCancelled = false
            installEscapeMonitor()
        }
        guard !dragCancelled, let start = dragStartExpanded else { return }
        let width = RailState.dragWidth(startExpanded: start, translation: translation)
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            dragWidth = width
            labelOpacity = RailState.labelOpacity(width: width)
        }
    }

    func edgeDragEnded(translation: CGFloat) {
        defer { finishDrag() }
        guard !dragCancelled, let start = dragStartExpanded else { return }
        setExpanded(RailState.settlesExpanded(startExpanded: start, translation: translation))
    }

    /// Esc посреди тяги: рейка возвращается туда, откуда её потянули. Жест ещё идёт, поэтому
    /// дальнейшие сдвиги до отпускания игнорируются.
    func cancelEdgeDrag() {
        guard let start = dragStartExpanded, !dragCancelled else { return }
        dragCancelled = true
        setExpanded(start)
    }

    private func finishDrag() {
        dragStartExpanded = nil
        dragCancelled = false
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
    }

    private func installEscapeMonitor() {
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == Self.escapeKeyCode, let self else { return event }
            MainActor.assumeIsolated { self.cancelEdgeDrag() }
            return nil
        }
    }

    // MARK: - Движение

    private static let escapeKeyCode: UInt16 = 53

    private static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Пружина без перелёта: края у рейки нет, куда ей «перелетать».
    static var widthAnimation: Animation {
        reduceMotion ? .easeInOut(duration: 0.15) : .spring(duration: 0.46, bounce: 0)
    }

    static func labelAnimation(expanding: Bool) -> Animation {
        if reduceMotion { return .easeInOut(duration: 0.15) }
        return expanding
            ? .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.3).delay(0.12)
            : .timingCurve(0.4, 0, 1, 1, duration: 0.16)
    }
}
#endif
