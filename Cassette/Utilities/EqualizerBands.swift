// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation

/// The ten ISO bands of the equalizer and what they add up to.
nonisolated enum EqualizerBands {
    static let frequencies: [Double] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let bandwidth: Double = 1
    static let gainRange: ClosedRange<Double> = -12...12
    static let step: Double = 0.5
    static let flat = [Double](repeating: 0, count: frequencies.count)

    static func snapped(_ gain: Double) -> Double {
        let stepped = (gain / step).rounded() * step
        return min(max(stepped, gainRange.lowerBound), gainRange.upperBound)
    }

    /// How far the whole signal goes down so that no frequency comes out louder than it went in.
    /// Neighbouring bands overlap, so the peak of their sum counts, not the highest single band.
    static func headroom(for gains: [Double]) -> Double {
        guard gains.contains(where: { $0 > 0 }) else { return 0 }
        func level(_ octave: Double) -> Double { response(at: 20 * pow(2, octave), gains: gains) }
        // A sweep in twelfths of an octave can step over the top itself: the second one goes around it.
        let top = stride(from: 0.0, through: 119, by: 1).map { $0 / 12 }.max { level($0) < level($1) } ?? 0
        let peak = stride(from: -20.0, through: 20, by: 1).map { level(top + $0 / 240) }.max() ?? 0
        return -max(peak, 0)
    }

    /// Gain in dB at `frequency` with every band applied: the same peaking filters AVAudioUnitEQ runs.
    static func response(at frequency: Double, gains: [Double], sampleRate: Double = 44100) -> Double {
        let phase = 2 * Double.pi * frequency / sampleRate
        func power(_ b0: Double, _ b1: Double, _ b2: Double) -> Double {
            let re = b0 + b1 * cos(phase) + b2 * cos(2 * phase)
            let im = b1 * sin(phase) + b2 * sin(2 * phase)
            return re * re + im * im
        }
        return zip(frequencies, gains).reduce(0) { sum, band in
            let (center, gain) = band
            let amplitude = pow(10, gain / 40)
            let omega = 2 * Double.pi * center / sampleRate
            let alpha = sin(omega) * sinh(M_LN2 / 2 * bandwidth * omega / sin(omega))
            let b1 = -2 * cos(omega)
            return sum + 10 * log10(
                power(1 + alpha * amplitude, b1, 1 - alpha * amplitude)
                    / power(1 + alpha / amplitude, b1, 1 - alpha / amplitude)
            )
        }
    }
}

nonisolated enum EqualizerPreset: CaseIterable, Sendable {
    case flat, bassBoost, bassCut, voice, bright, soft, rock, electronic, jazz, night

    /// The preset whose curve this is; nil for a hand-made one.
    init?(gains: [Double]) {
        guard let match = Self.allCases.first(where: { $0.gains == gains }) else { return nil }
        self = match
    }

    var title: String {
        switch self {
        case .flat: "Ровно"
        case .bassBoost: "Больше баса"
        case .bassCut: "Меньше баса"
        case .voice: "Голос"
        case .bright: "Ярче"
        case .soft: "Мягче"
        case .rock: "Рок"
        case .electronic: "Электроника"
        case .jazz: "Джаз"
        case .night: "Тихо ночью"
        }
    }

    var gains: [Double] {
        switch self {
        case .flat: EqualizerBands.flat
        case .bassBoost: [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]
        case .bassCut: [-6, -5, -4, -2, 0, 0, 0, 0, 0, 0]
        case .voice: [-4, -3, -1, 1, 3, 4, 4, 3, 1, -1]
        case .bright: [0, 0, 0, 0, 0, 1, 2, 4, 5, 6]
        case .soft: [1, 1, 1, 0, 0, -1, -2, -3, -4, -5]
        case .rock: [5, 4, 2, 0, -1, -1, 1, 3, 4, 4]
        case .electronic: [5, 5, 2, 0, -2, 0, 1, 2, 4, 5]
        case .jazz: [3, 2, 1, 2, -1, -1, 0, 1, 2, 3]
        // The low end goes through walls, sharp highs wake: both step back, voices stay readable.
        case .night: [-6, -4, -2, 0, 2, 3, 2, 0, -2, -4]
        }
    }
}
