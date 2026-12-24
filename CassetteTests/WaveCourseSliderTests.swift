#if os(iOS)
import Testing
import SwiftUI
import UIKit
@testable import Cassette

/// Ползунок «Только моё · Незнакомое»: одно значение с точкой карты, один поворот курса на шаг.
@MainActor
@Suite struct WaveCourseSliderTests {
    @MainActor private final class Calls {
        var courses: [WavePoint] = []
        var drafts: [WavePoint?] = []
        var tunes: [WaveTune] = []
    }

    /// Ползунки сверху вниз, как их видит человек.
    private func sliders(_ data: WaveScreenData, calls: Calls, check: ([UISlider]) throws -> Void) throws {
        try show(data, calls: calls) { window in
            func find(_ view: UIView) -> [UISlider] { (view as? UISlider).map { [$0] } ?? view.subviews.flatMap(find) }
            let found = find(window).sorted { $0.convert($0.bounds, to: window).minY < $1.convert($1.bounds, to: window).minY }
            try #require(found.count == 2)
            try check(found)
        }
    }

    private func show(_ data: WaveScreenData, calls: Calls, check: (UIWindow) throws -> Void) throws {
        var actions = WaveActions()
        actions.setCourse = { calls.courses.append($0) }
        actions.setDraft = { calls.drafts.append($0) }
        actions.setTune = { calls.tunes.append($0) }
        let view = WaveTuneControls(data: data, tune: WaveTune(flow: 0.3), accent: .red, isSteering: .constant(false), actions: actions)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        try check(window)
    }

    private func share(_ slider: UISlider) -> Double {
        Double((slider.value - slider.minimumValue) / (slider.maximumValue - slider.minimumValue))
    }

    @Test("Первый ползунок показывает курс x в границах карты, при тяге точки её черновик")
    func firstSliderShowsTheCourse() throws {
        let bounds = WaveFixtures.map.bounds
        try sliders(WaveFixtures.playing, calls: Calls()) { found in
            #expect(found[0].isEnabled)
            #expect(abs(share(found[0]) - (WaveFixtures.home.x - bounds.minX) / (bounds.maxX - bounds.minX)) < 0.001)
        }
        try sliders(WaveFixtures.dragging, calls: Calls()) { found in
            #expect(abs(share(found[0]) - (0.3 - bounds.minX) / (bounds.maxX - bounds.minX)) < 0.001)
        }
    }

    @Test("Без карты ползунок курса неактивен, «Похожие на эту» работает")
    func noMapDisablesTheCourse() throws {
        var data = WaveFixtures.playing
        data.map = nil
        try sliders(data, calls: Calls()) { found in
            #expect(!found[0].isEnabled && found[1].isEnabled)
        }
    }

    /// То, что двигает VoiceOver: SwiftUI строит дерево доступности, только когда включён помощник.
    private func adjustables(in window: UIWindow) throws -> [NSObject] {
        let library = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW)
        let enable = try #require(dlsym(library, "_AXSSetAutomationEnabled"))
        unsafeBitCast(enable, to: (@convention(c) (Int32) -> Void).self)(1)
        window.layoutIfNeeded()
        func walk(_ node: NSObject) -> [NSObject] {
            let count = node.accessibilityElementCount()
            var children = count == NSNotFound ? [] : (0..<count).compactMap { node.accessibilityElement(at: $0) as? NSObject }
            if children.isEmpty, let view = node as? UIView { children = view.subviews }
            return [node] + children.flatMap(walk)
        }
        return walk(window).filter { $0.accessibilityTraits.contains(.adjustable) }
    }

    @Test("Шаг VoiceOver поворачивает курс и разность сразу, один раз, без тяги")
    func stepSetsTheCourseOnce() throws {
        let calls = Calls()
        try show(WaveFixtures.playing, calls: calls) { window in
            let found = try adjustables(in: window)
            try #require(found.map(\.accessibilityLabel) == ["Моё или незнакомое", "Похожие или разные песни"])
            found[0].accessibilityDecrement()
            found[1].accessibilityIncrement()
        }
        #expect(calls.courses.count == 1 && calls.tunes.count == 1)
        let course = try #require(calls.courses.first)
        #expect(course.x < WaveFixtures.home.x && course.y == WaveFixtures.home.y)
        #expect(calls.tunes.first.map { $0.flow > 0.3 } == true)
        #expect(calls.drafts.isEmpty)
    }
}
#endif
