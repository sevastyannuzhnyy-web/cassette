// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation
import Observation

/// Snapshot of the equalizer for the output in use, passed to ReplayGainService.
nonisolated struct EqualizerConfig: Sendable, Equatable {
    let isOn: Bool
    let gains: [Double]

    static let off = EqualizerConfig(isOn: false, gains: EqualizerBands.flat)
}

/// What one output remembers.
nonisolated struct EqualizerSetting: Codable, Equatable, Sendable {
    var isOn = false
    var gains = EqualizerBands.flat
    /// The last hand-made curve, so that trying a preset does not lose it.
    var custom: [Double]?

    var title: String {
        guard isOn else { return "Выкл" }
        return EqualizerPreset(gains: gains)?.title ?? "Свой"
    }

    /// A stored curve of another shape or out of bounds must not reach the audio unit.
    fileprivate var sanitized: EqualizerSetting {
        func valid(_ curve: [Double]?) -> [Double]? {
            guard let curve, curve.count == EqualizerBands.frequencies.count else { return nil }
            return curve.map(EqualizerBands.snapped)
        }
        return EqualizerSetting(isOn: isOn, gains: valid(gains) ?? EqualizerBands.flat, custom: valid(custom))
    }
}

/// The equalizer of every output, persisted in UserDefaults. An output nobody has touched is flat.
/// AppContainer feeds `output` from the audio route and `changes` to ReplayGainService.
@Observable
@MainActor
final class EqualizerSettings {
    /// The output in use: `current` and the sound follow it.
    var output: AudioOutput {
        didSet { if output != oldValue { publish() } }
    }

    private var byOutput: [String: EqualizerSetting]
    /// What «Сбросить» took away, by output, until the next edit there.
    private var beforeReset: [String: EqualizerSetting] = [:]

    /// Configs for the audio unit, newest only, starting with the stored one.
    @ObservationIgnored let changes: AsyncStream<EqualizerConfig>
    @ObservationIgnored private let continuation: AsyncStream<EqualizerConfig>.Continuation
    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "cassette.equalizer.outputs"

    init(output: AudioOutput = AudioOutput(kind: .speaker, name: ""), defaults: UserDefaults = .standard) {
        self.output = output
        self.defaults = defaults
        let stored = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([String: EqualizerSetting].self, from: $0) }
        byOutput = (stored ?? [:]).mapValues(\.sanitized)
        (changes, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
        publish()
    }

    // MARK: - State

    var current: EqualizerSetting { byOutput[output.key] ?? EqualizerSetting() }

    var config: EqualizerConfig { EqualizerConfig(isOn: current.isOn, gains: current.gains) }

    var canReset: Bool { current.gains != EqualizerBands.flat }

    var canRestore: Bool { beforeReset[output.key] != nil }

    // MARK: - Edits

    func setOn(_ isOn: Bool) {
        edit { $0.isOn = isOn }
    }

    /// Moving a band or choosing a curve turns the equalizer on: what is touched is heard.
    func setGain(_ gain: Double, band: Int) {
        edit {
            $0.isOn = true
            $0.gains[band] = EqualizerBands.snapped(gain)
            if EqualizerPreset(gains: $0.gains) == nil { $0.custom = $0.gains }
        }
    }

    func choose(_ gains: [Double]) {
        edit {
            $0.isOn = true
            $0.gains = gains
        }
    }

    func reset() {
        let before = current
        edit { $0.gains = EqualizerBands.flat }
        beforeReset[output.key] = before
    }

    func restore() {
        guard let before = beforeReset[output.key] else { return }
        edit { $0 = before }
    }

    private func edit(_ change: (inout EqualizerSetting) -> Void) {
        var setting = current
        change(&setting)
        beforeReset[output.key] = nil
        byOutput[output.key] = setting
        if let data = try? JSONEncoder().encode(byOutput) { defaults.set(data, forKey: Self.key) }
        publish()
    }

    private func publish() {
        continuation.yield(config)
    }
}
