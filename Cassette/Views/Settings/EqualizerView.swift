// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

/// Settings row: the curve of the output in use, opens the equalizer.
struct EqualizerSettingsRow: View {
    let settings: EqualizerSettings
    #if os(macOS)
    @State private var showsEqualizer = false
    #endif

    var body: some View {
        #if os(iOS)
        NavigationLink {
            EqualizerView(settings: settings)
        } label: {
            LabeledContent {
                Text(verbatim: settings.current.title)
            } label: {
                label
            }
        }
        #else
        Button {
            showsEqualizer = true
        } label: {
            LabeledContent {
                HStack(spacing: CassetteSpacing.xs) {
                    Text(verbatim: settings.current.title)
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            } label: {
                label
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showsEqualizer) {
            NavigationStack {
                EqualizerView(settings: settings)
            }
            // Low enough for a 14-inch screen with the Dock: under it «Готово» cannot be clicked.
            .frame(width: 540, height: 520)
        }
        #endif
    }

    private var label: some View {
        Label {
            Text(verbatim: "Эквалайзер")
        } icon: {
            SettingsIcon(systemImage: "slider.vertical.3")
        }
    }
}

/// Ten bands and the presets for the output in use; a new output brings its own curve onto the screen.
struct EqualizerView: View {
    let settings: EqualizerSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption) private var tileWidth: CGFloat = 74
    #if os(macOS)
    @Environment(\.dismiss) private var dismiss
    #endif

    private var glide: Animation? { reduceMotion ? nil : .smooth(duration: 0.25) }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { settings.current.isOn }, set: { settings.setOn($0) })) {
                    Label {
                        Text(verbatim: settings.output.name)
                    } icon: {
                        SettingsIcon(systemImage: settings.output.systemImage)
                    }
                }
                .accessibilityLabel(Text(verbatim: "Эквалайзер, \(settings.output.name)"))
            }

            Section {
                EqualizerBandsView(settings: settings, glide: glide)
                    // Another output mid-drag: the finger must not go on moving a band of the new one.
                    .id(settings.output.key)
            }

            Section {
                presets
                    .listRowInsets(EdgeInsets(top: CassetteSpacing.s, leading: CassetteSpacing.s,
                                              bottom: CassetteSpacing.s, trailing: CassetteSpacing.s))
            }
        }
        .formStyle(.grouped)
        .navigationTitle(Text(verbatim: "Эквалайзер"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            #if os(iOS)
            ToolbarItem(placement: .primaryAction) { resetButton }
            #else
            ToolbarItem(placement: .cancellationAction) { resetButton }
            ToolbarItem(placement: .confirmationAction) {
                Button { dismiss() } label: { Text(verbatim: "Готово") }
            }
            #endif
        }
    }

    private var resetButton: some View {
        Button {
            withAnimation(glide) {
                if settings.canRestore { settings.restore() } else { settings.reset() }
            }
        } label: {
            Text(verbatim: settings.canRestore ? "Вернуть" : "Сбросить")
        }
        .disabled(!settings.canRestore && !settings.canReset)
    }

    private var presets: some View {
        let columns = [GridItem(.adaptive(minimum: tileWidth), spacing: CassetteSpacing.xs, alignment: .top)]
        return LazyVGrid(columns: columns, spacing: CassetteSpacing.xs) {
            ForEach(EqualizerPreset.allCases, id: \.self) { preset in
                tile(preset.title, gains: preset.gains)
            }
            if let custom = settings.current.custom {
                tile("Свой", gains: custom)
            }
        }
    }

    private func tile(_ title: String, gains: [Double]) -> some View {
        let isSelected = settings.current.gains == gains
        let isLit = isSelected && settings.current.isOn
        return Button {
            withAnimation(glide) { settings.choose(gains) }
        } label: {
            VStack(spacing: CassetteSpacing.xs) {
                EqualizerCurveShape(gains: EqualizerCurve(gains), range: 8)
                    .stroke(isLit ? AnyShapeStyle(CassetteColors.accent) : AnyShapeStyle(.tertiary),
                            style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .frame(height: 26)
                Text(verbatim: title)
                    .font(.caption)
                    .foregroundStyle(isLit ? AnyShapeStyle(CassetteColors.accentForeground) : AnyShapeStyle(.primary))
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center)
            }
            .padding(.vertical, CassetteSpacing.s)
            .padding(.horizontal, CassetteSpacing.xs)
            .frame(maxWidth: .infinity)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: CassetteCornerRadius.large)
                        .fill(isLit ? AnyShapeStyle(CassetteColors.accentBackground) : AnyShapeStyle(.quinary))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Bands

/// Ten vertical bands joined by their curve. A band is dragged from anywhere in its column by the distance the
/// finger travels, so a touch alone never moves it; a double tap puts it at zero.
private struct EqualizerBandsView: View {
    let settings: EqualizerSettings
    let glide: Animation?

    private struct Drag {
        let band: Int
        let gain: Double
    }

    @State private var drag: Drag?
    @State private var width: CGFloat = 0
    @ScaledMetric(relativeTo: .subheadline) private var readoutHeight: CGFloat = 20
    @ScaledMetric(relativeTo: .caption2) private var scaledLabel: CGFloat = 11

    #if os(macOS)
    private static let plotHeight: CGFloat = 150
    #else
    private static let plotHeight: CGFloat = 208
    #endif
    private static let knob: CGFloat = 16
    private static let scaleWidth: CGFloat = 28

    private var gains: [Double] { settings.current.gains }
    private var isOn: Bool { settings.current.isOn }
    private var count: Int { EqualizerBands.frequencies.count }
    /// On a 320 pt screen the columns need the scale's width more.
    private var leading: CGFloat { width >= 300 ? Self.scaleWidth : 0 }
    private var column: CGFloat { max(width - leading, 0) / CGFloat(count) }
    /// Labels grow with the text size only as far as «125» fits its column.
    private var labelFont: Font { .system(size: min(scaledLabel, max(11, column * 0.5))) }
    private var travel: CGFloat { Self.plotHeight - Self.knob }
    private var tint: AnyShapeStyle { isOn ? AnyShapeStyle(CassetteColors.accent) : AnyShapeStyle(.tertiary) }

    var body: some View {
        VStack(spacing: 0) {
            readout
            VStack(spacing: CassetteSpacing.s) {
                plot
                    .frame(height: Self.plotHeight)
                frequencies
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture(count: 2).onEnded { tap in
                guard let band = band(at: tap.location.x) else { return }
                withAnimation(glide) { settings.setGain(0, band: band) }
            })
            #if os(iOS)
            .gesture(EqualizerPan(onChanged: dragged, onEnded: { drag = nil }))
            #else
            .gesture(DragGesture(minimumDistance: 1)
                .onChanged { dragged(startX: $0.startLocation.x, distance: $0.translation.height) }
                .onEnded { _ in drag = nil })
            #endif
            .accessibilityHidden(true)
            .overlay { accessibleBands }
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .padding(.vertical, CassetteSpacing.xs)
    }

    // MARK: Drawing

    /// The value under the finger. The line keeps its place when nothing is dragged.
    private var readout: some View {
        ZStack {
            if let drag {
                Text(verbatim: "\(EqualizerText.frequency(drag.band)) Гц  \(EqualizerText.gain(gains[drag.band])) дБ")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
        }
        .frame(maxWidth: .infinity, minHeight: readoutHeight)
        .accessibilityHidden(true)
    }

    private var plot: some View {
        ZStack(alignment: .topLeading) {
            if leading > 0 {
                ForEach([12.0, 0, -12], id: \.self) { mark in
                    Text(verbatim: EqualizerText.gain(mark))
                        .font(labelFont)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .position(x: Self.scaleWidth / 2 - CassetteSpacing.xs, y: y(mark))
                }
            }
            ForEach(0..<count, id: \.self) { band in
                Capsule()
                    .fill(.quaternary)
                    .frame(width: 2, height: travel)
                    .position(x: x(band), y: Self.plotHeight / 2)
            }
            Rectangle()
                .fill(.quaternary)
                .frame(width: max(width - leading, 0), height: 1)
                .position(x: leading + max(width - leading, 0) / 2, y: y(0))
            curve
                .stroke(tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                .frame(width: max(width - leading, 0), height: travel)
                .offset(x: leading, y: Self.knob / 2)
            ForEach(0..<count, id: \.self) { band in
                Circle()
                    .fill(tint)
                    .background(CassetteColors.backgroundTertiary, in: Circle())
                    .frame(width: Self.knob, height: Self.knob)
                    .scaleEffect(drag?.band == band && glide != nil ? 1.4 : 1)
                    .animation(glide, value: drag?.band)
                    .position(x: x(band), y: y(gains[band]))
            }
        }
    }

    private var curve: EqualizerCurveShape {
        EqualizerCurveShape(gains: EqualizerCurve(gains), range: EqualizerBands.gainRange.upperBound)
    }

    private var frequencies: some View {
        HStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { band in
                Text(verbatim: EqualizerText.frequency(band))
                    .font(labelFont)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: column)
            }
        }
        .padding(.leading, leading)
    }

    private var accessibleBands: some View {
        HStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { band in
                Color.clear
                    .accessibilityElement()
                    .accessibilityLabel(Text(verbatim: EqualizerText.spokenFrequency(band)))
                    .accessibilityValue(Text(verbatim: EqualizerText.spokenGain(gains[band])))
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: settings.setGain(gains[band] + 1, band: band)
                        case .decrement: settings.setGain(gains[band] - 1, band: band)
                        @unknown default: break
                        }
                    }
            }
        }
        .padding(.leading, leading)
        .allowsHitTesting(false)
    }

    // MARK: Geometry

    private func x(_ band: Int) -> CGFloat {
        leading + column * (CGFloat(band) + 0.5)
    }

    private func y(_ gain: Double) -> CGFloat {
        Self.plotHeight / 2 - travel / 2 * gain / EqualizerBands.gainRange.upperBound
    }

    private func band(at x: CGFloat) -> Int? {
        guard column > 0, x >= leading else { return nil }
        return min(Int((x - leading) / column), count - 1)
    }

    private func dragged(startX: CGFloat, distance: CGFloat) {
        if drag == nil, let band = band(at: startX) { drag = Drag(band: band, gain: gains[band]) }
        guard let drag else { return }
        let before = gains[drag.band]
        settings.setGain(drag.gain - distance / (travel / 2) * EqualizerBands.gainRange.upperBound, band: drag.band)
        let after = gains[drag.band]
        if after != before, after == 0 || abs(after) == EqualizerBands.gainRange.upperBound {
            HapticFeedback.selection.trigger()
        }
    }
}

#if os(iOS)
/// A pan that begins only vertically and then goes first: the form does not scroll under a moving band,
/// while a sideways swipe over the bands is still the way back.
private struct EqualizerPan: UIGestureRecognizerRepresentable {
    let onChanged: (_ startX: CGFloat, _ distance: CGFloat) -> Void
    let onEnded: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.delegate = context.coordinator
        recognizer.maximumNumberOfTouches = 1
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed:
            // Without this the band jumps by the distance it took to recognize the pan.
            if recognizer.state == .began { recognizer.setTranslation(.zero, in: recognizer.view) }
            let translation = context.converter.localTranslation ?? .zero
            onChanged(context.converter.localLocation.x - translation.x, translation.y)
        case .ended, .cancelled, .failed:
            onEnded()
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.y) > abs(velocity.x)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool {
            other is UIPanGestureRecognizer
        }
    }
}
#endif

// MARK: - Curve

/// Band gains as one animatable value.
nonisolated struct EqualizerCurve: VectorArithmetic {
    var values: [Double]

    init(_ values: [Double]) { self.values = values }

    static let zero = EqualizerCurve(EqualizerBands.flat)

    static func + (a: Self, b: Self) -> Self { Self(zip(a.values, b.values).map(+)) }
    static func - (a: Self, b: Self) -> Self { Self(zip(a.values, b.values).map(-)) }
    mutating func scale(by factor: Double) { values = values.map { $0 * factor } }
    var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } }
}

/// A smooth line through the middle of every column, level out to both edges. It never swings past a band.
nonisolated struct EqualizerCurveShape: Shape {
    var gains: EqualizerCurve
    /// The gain at the top edge, in dB.
    let range: Double

    var animatableData: EqualizerCurve {
        get { gains }
        set { gains = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let column = rect.width / CGFloat(gains.values.count)
        let points = gains.values.enumerated().map { (index: Int, gain: Double) in
            CGPoint(x: rect.minX + column * (CGFloat(index) + 0.5), y: rect.midY - rect.height / 2 * gain / range)
        }
        guard let first = points.first, let last = points.last else { return Path() }
        let rises = zip(points, points.dropFirst()).map { $1.y - $0.y }
        // Monotone slopes: level at a peak, the harmonic mean of both sides on the way up or down.
        let inner: [CGFloat] = zip(rises, rises.dropFirst()).map { (before: CGFloat, after: CGFloat) in
            let product = before * after
            return product > 0 ? 2 * product / (before + after) : 0
        }
        let slopes: [CGFloat] = [0] + inner + [0]

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: first.y))
        path.addLine(to: first)
        for index in points.indices.dropLast() {
            let from = points[index], to = points[index + 1]
            path.addCurve(
                to: to,
                control1: CGPoint(x: from.x + column / 3, y: from.y + slopes[index] / 3),
                control2: CGPoint(x: to.x - column / 3, y: to.y - slopes[index + 1] / 3)
            )
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: last.y))
        return path
    }
}

// MARK: - Text

nonisolated enum EqualizerText {
    static func frequency(_ band: Int) -> String {
        let hertz = Int(EqualizerBands.frequencies[band])
        return hertz >= 1000 ? "\(hertz / 1000)к" : "\(hertz)"
    }

    /// «+3,5», «−2», «0».
    static func gain(_ gain: Double) -> String {
        let sign = gain > 0 ? "+" : gain < 0 ? "−" : ""
        return sign + number(gain)
    }

    static func spokenFrequency(_ band: Int) -> String {
        let hertz = Int(EqualizerBands.frequencies[band])
        guard hertz >= 1000 else { return "\(hertz) " + form(Double(hertz), "герц", "герца", "герц") }
        let kilo = hertz / 1000
        return "\(kilo) " + form(Double(kilo), "килогерц", "килогерца", "килогерц")
    }

    static func spokenGain(_ gain: Double) -> String {
        let sign = gain > 0 ? "плюс " : gain < 0 ? "минус " : ""
        let unit = form(abs(gain), "децибел", "децибела", "децибел")
        return "\(sign)\(number(gain)) \(unit)"
    }

    private static func number(_ value: Double) -> String {
        abs(value).formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "ru_RU")))
    }

    private static func form(_ value: Double, _ one: String, _ few: String, _ many: String) -> String {
        value == value.rounded() ? Int(value).ruForm(one, few, many) : few
    }
}
