// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import AVFoundation
import Foundation
import Testing
@testable import Cassette

private let airPods = AudioOutput(kind: .bluetooth, name: "AirPods Pro")
private let speaker = AudioOutput(kind: .speaker, name: "Динамик iPhone")

private func curve(_ gains: [Int: Double]) -> [Double] {
    EqualizerBands.frequencies.indices.map { gains[$0] ?? 0 }
}

extension ReplayGainService {
    var level: Float { eqNode.globalGain }
    var bandGains: [Float] { eqNode.bands.map(\.gain) }
}

// MARK: - Полосы и пресеты

@Suite("Эквалайзер: полосы и пресеты")
struct EqualizerBandsTests {

    @Test("пресеты: десять полос, до ±6 дБ, шаг полосы, все разные")
    func presetsAreValid() {
        for preset in EqualizerPreset.allCases {
            #expect(preset.gains.count == EqualizerBands.frequencies.count)
            #expect(preset.gains.allSatisfy { abs($0) <= 6 && EqualizerBands.snapped($0) == $0 })
            #expect(EqualizerPreset(gains: preset.gains) == preset)
        }
        #expect(EqualizerPreset(gains: curve([3: 1.5])) == nil)
    }

    @Test("значение полосы держится в ±12 и на шаге 0,5", arguments: [
        (13.0, 12.0), (-40, -12), (3.2, 3), (3.3, 3.5), (-0.2, 0),
    ])
    func gainIsSnapped(raw: Double, expected: Double) {
        #expect(EqualizerBands.snapped(raw) == expected)
    }

    @Test("без подъёма уровень не трогаем")
    func cutsNeedNoHeadroom() {
        #expect(EqualizerBands.headroom(for: EqualizerBands.flat) == 0)
        #expect(EqualizerBands.headroom(for: EqualizerPreset.bassCut.gains) == 0)
    }

    @Test("одна полоса снижает уровень на свой подъём, соседние складываются")
    func headroomFollowsTheSumOfBands() {
        #expect(abs(EqualizerBands.headroom(for: curve([5: 6])) + 6) < 0.05)
        #expect(EqualizerBands.headroom(for: EqualizerPreset.bassBoost.gains) < -7)
        #expect(EqualizerBands.headroom(for: [Double](repeating: 12, count: 10)) < -19)
    }

    @Test("после запаса ни одна частота не громче исходной", arguments: [
        curve([5: 0.5]), curve([5: 6]), curve([5: 12]), curve([4: 7, 5: -12]), [Double](repeating: 12, count: 10),
    ] + EqualizerPreset.allCases.map(\.gains))
    func headroomCoversEveryFrequency(gains: [Double]) {
        let headroom = EqualizerBands.headroom(for: gains)
        let loudest = stride(from: 0.0, through: 9.96, by: 0.001)
            .map { EqualizerBands.response(at: 20 * pow(2, $0), gains: gains) }.max() ?? 0
        #expect(loudest + headroom < 0.001)
        #expect(headroom <= 0 && headroom > -max(loudest, 0) - 0.01)
    }

    @Test("складывается с ReplayGain в пределах узла")
    func totalGainAddsUp() {
        let boost = curve([5: 6])
        #expect(abs(ReplayGainService.totalGain(replayGain: -8, equalizerGains: boost) + 14) < 0.05)
        #expect(abs(ReplayGainService.totalGain(replayGain: 4, equalizerGains: boost) + 2) < 0.05)
        #expect(ReplayGainService.totalGain(replayGain: -8, equalizerGains: EqualizerBands.flat) == -8)
        #expect(ReplayGainService.totalGain(replayGain: -95, equalizerGains: boost) == -96)
        #expect(ReplayGainService.totalGain(replayGain: 30, equalizerGains: EqualizerBands.flat) == 24)
    }

    @Test("VoiceOver читает частоту и значение словами")
    func spokenText() {
        #expect(EqualizerText.spokenFrequency(2) == "125 герц")
        #expect(EqualizerText.spokenFrequency(0) == "32 герца")
        #expect(EqualizerText.spokenFrequency(5) == "1 килогерц")
        #expect(EqualizerText.spokenFrequency(9) == "16 килогерц")
        #expect(EqualizerText.spokenGain(3) == "плюс 3 децибела")
        #expect(EqualizerText.spokenGain(-1) == "минус 1 децибел")
        #expect(EqualizerText.spokenGain(11) == "плюс 11 децибел")
        #expect(EqualizerText.spokenGain(3.5) == "плюс 3,5 децибела")
        #expect(EqualizerText.gain(-2) == "−2")
    }
}

// MARK: - Настройки по выходам

@MainActor
@Suite("Эквалайзер: настройки выходов")
struct EqualizerSettingsTests {
    private let defaults: UserDefaults

    init() throws {
        defaults = try #require(UserDefaults(suiteName: "test-equalizer-\(UUID().uuidString)"))
    }

    private func make(_ output: AudioOutput = airPods) -> EqualizerSettings {
        EqualizerSettings(output: output, defaults: defaults)
    }

    @Test("новый выход ровный и выключен")
    func untouchedOutputIsFlat() {
        let settings = make()
        #expect(settings.config == .off)
        #expect(settings.current.title == "Выкл")
    }

    @Test("у каждого выхода своя кривая, при смене выхода она сразу уходит в звук", .timeLimit(.minutes(1)))
    func eachOutputKeepsItsOwn() async {
        let settings = make()
        settings.choose(EqualizerPreset.rock.gains)
        settings.output = speaker
        #expect(settings.config == .off)
        settings.choose(EqualizerPreset.voice.gains)

        var changes = settings.changes.makeAsyncIterator()
        settings.output = airPods
        #expect(await changes.next() == EqualizerConfig(isOn: true, gains: EqualizerPreset.rock.gains))
        settings.output = speaker
        #expect(await changes.next() == EqualizerConfig(isOn: true, gains: EqualizerPreset.voice.gains))
    }

    @Test("переживает перезапуск, и «Свой» тоже")
    func survivesRelaunch() {
        let first = make()
        first.setGain(4.5, band: 1)
        first.choose(EqualizerPreset.jazz.gains)
        first.setOn(false)

        let second = make()
        #expect(second.current == first.current)
        #expect(second.current.gains == EqualizerPreset.jazz.gains)
        #expect(second.current.custom == curve([1: 4.5]))
        second.output = speaker
        #expect(second.config == .off)
    }

    @Test("испорченное сохранение не доходит до звука")
    func brokenStorageIsSanitized() throws {
        let broken = [
            airPods.key: EqualizerSetting(isOn: true, gains: [1, 2, 3], custom: [4]),
            speaker.key: EqualizerSetting(isOn: true, gains: [Double](repeating: 90, count: 10), custom: nil),
        ]
        defaults.set(try JSONEncoder().encode(broken), forKey: "cassette.equalizer.outputs")
        let settings = make()
        #expect(settings.config == EqualizerConfig(isOn: true, gains: EqualizerBands.flat))
        #expect(settings.current.custom == nil)
        settings.output = speaker
        #expect(settings.current.gains.allSatisfy { $0 == 12 })
    }

    @Test("тяга полосы включает эквалайзер и делает кривую своей")
    func draggingMakesItCustom() {
        let settings = make()
        settings.choose(EqualizerPreset.rock.gains)
        #expect(settings.current.title == "Рок")
        settings.setOn(false)
        settings.setGain(9.1, band: 0)
        #expect(settings.current.isOn)
        #expect(settings.current.title == "Свой")
        #expect(settings.current.gains[0] == 9)
        #expect(settings.current.custom == settings.current.gains)
    }

    @Test("«Сбросить» даёт ровно, «Вернуть» прежнее целиком")
    func resetAndRestore() {
        let settings = make()
        settings.setGain(5, band: 3)
        settings.setGain(-2, band: 7)
        let before = settings.current

        settings.reset()
        #expect(settings.current.gains == EqualizerBands.flat)
        #expect(settings.canRestore)
        settings.output = speaker
        #expect(!settings.canRestore)
        settings.output = airPods
        settings.restore()
        #expect(settings.current == before)
        #expect(!settings.canRestore)
    }

    @Test("после новой правки возвращать уже нечего")
    func editDropsRestore() {
        let settings = make()
        settings.setGain(5, band: 3)
        settings.reset()
        settings.setGain(1, band: 0)
        #expect(!settings.canRestore)
    }
}

// MARK: - Узел

@Suite("Эквалайзер: узел")
struct EqualizerNodeTests {
    private let rock = EqualizerConfig(isOn: true, gains: EqualizerPreset.rock.gains)
    private let leveling = ReplayGainConfig(enabled: true, mode: .track, preAmp: 0, preventClipping: false)

    private func song(gain: Double) -> DisplayableSong {
        DisplayableSong(
            id: "a", title: "a", artist: nil, albumId: nil, albumName: nil, artistId: nil,
            genre: nil, duration: 300, trackNumber: nil, isDownloaded: false, coverArtId: nil, audioFormat: nil,
            replayGainTrackGain: gain, replayGainTrackPeak: nil, replayGainAlbumGain: nil, replayGainAlbumPeak: nil,
            replayGainBaseGain: nil, replayGainFallbackGain: nil
        )
    }

    @Test("выключен: полосы на нуле, уровень один ReplayGain")
    func offLeavesReplayGainAlone() async {
        let service = ReplayGainService()
        await service.apply(equalizer: EqualizerConfig(isOn: false, gains: EqualizerPreset.rock.gains))
        await service.apply(track: song(gain: -7), config: leveling)
        #expect(await service.bandGains.allSatisfy { $0 == 0 })
        #expect(await service.level == -7)
    }

    @Test("новая песня и остановка меняют только ReplayGain")
    func equalizerOutlivesTheTrack() async {
        let headroom = Float(EqualizerBands.headroom(for: EqualizerPreset.rock.gains))
        let service = ReplayGainService()
        await service.apply(track: song(gain: -7), config: leveling)
        await service.apply(equalizer: rock)
        #expect(await service.level == -7 + headroom)
        await service.apply(track: song(gain: 2), config: leveling)
        #expect(await service.level == 2 + headroom)
        await service.resetGain()
        #expect(await service.level == headroom)
        #expect(await service.bandGains == EqualizerPreset.rock.gains.map { Float($0) })

        await service.apply(equalizer: .off)
        #expect(await service.level == 0)
        #expect(await service.bandGains.allSatisfy { $0 == 0 })
    }

    @MainActor
    @Test("правка в настройках доходит до узла приложения", .timeLimit(.minutes(1)))
    func settingsReachTheNode() async throws {
        let container = try AppContainer(inMemory: true)
        // Настоящий выход приходит когда успеет, и правка осталась бы у прежнего.
        await container.setup(outputs: AsyncStream { $0.finish() })
        let settings = container.equalizerSettings
        let before = settings.current
        defer {
            settings.choose(before.gains)
            settings.setOn(before.isOn)
        }
        settings.choose(EqualizerPreset.bright.gains)
        let expected = EqualizerPreset.bright.gains.map { Float($0) }
        while await container.replayGainService.bandGains != expected {
            try Task.checkCancellation()
            await Task.yield()
        }
    }
}

// MARK: - Звук

/// Синус через настоящий AVAudioEngine и узел, настроенный кодом приложения.
@Suite("Эквалайзер: звук", .serialized)
struct EqualizerSoundTests {
    private static let sampleRate = 44100.0

    private static func sine(_ frequency: Double, _ index: Int, _ amplitude: Double) -> Float {
        Float(amplitude * sin(2 * .pi * frequency * Double(index) / sampleRate))
    }

    /// Секунда звука; `change` срабатывает на половине.
    private func render(
        _ frequency: Double, _ config: EqualizerConfig, amplitude: Double = 0.1, replayGain: Float = 0,
        change: ((AVAudioUnitEQ) -> Void)? = nil
    ) throws -> [Float] {
        let node = ReplayGainService.makeNode()
        ReplayGainService.configure(node, equalizer: config, replayGain: replayGain)
        let engine = AVAudioEngine()
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate, channels: 2))
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 512)
        nonisolated(unsafe) var position = 0
        let source = AVAudioSourceNode(format: format) { _, _, count, list in
            for buffer in UnsafeMutableAudioBufferListPointer(list) {
                let samples = buffer.mData!.assumingMemoryBound(to: Float.self)
                for index in 0..<Int(count) { samples[index] = Self.sine(frequency, position + index, amplitude) }
            }
            position += Int(count)
            return noErr
        }
        engine.attach(source)
        engine.attach(node)
        engine.connect(source, to: node, format: format)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        try engine.start()
        defer { engine.stop() }

        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512))
        var output: [Float] = []
        var change = change
        while output.count < Int(Self.sampleRate) {
            if output.count >= Int(Self.sampleRate) / 2 {
                change?(node)
                change = nil
            }
            let status = try engine.renderOffline(512, to: buffer)
            try #require(status == .success)
            output += UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
        }
        return output
    }

    /// Уровень второй половины относительно синуса на входе, дБ.
    private func level(_ output: [Float], amplitude: Double = 0.1) -> Double {
        let tail = output.suffix(output.count / 2)
        let power = tail.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(tail.count)
        return 10 * log10(power * 2 / (amplitude * amplitude))
    }

    private func error(_ output: ArraySlice<Float>, _ frequency: Double) -> Float {
        output.indices.map { abs(output[$0] - Self.sine(frequency, $0, 0.1)) }.max() ?? 0
    }

    private func steepest(_ output: ArraySlice<Float>) -> Float {
        zip(output, output.dropFirst()).map { abs($1 - $0) }.max() ?? 0
    }

    @Test("+6 дБ на 1 кГц поднимает его над 100 Гц на 6 дБ, общий уровень уходит вниз на столько же")
    func boostIsHeard() throws {
        let config = EqualizerConfig(isOn: true, gains: curve([5: 6]))
        let kilohertz = level(try render(1000, config))
        let low = level(try render(100, config))
        #expect(abs(kilohertz - low - 6) < 0.2)
        #expect(abs(kilohertz) < 0.1)
    }

    @Test("выключенный отдаёт тот же сигнал", arguments: [60.0, 1000, 9000])
    func offChangesNothing(frequency: Double) throws {
        let output = try render(frequency, EqualizerConfig(isOn: false, gains: EqualizerPreset.rock.gains))
        #expect(error(output[...], frequency) < 1e-4)
    }

    @Test("вместе с ReplayGain: −6 дБ песни и кривая складываются")
    func replayGainStillWorks() throws {
        let config = EqualizerConfig(isOn: true, gains: curve([5: 6]))
        #expect(abs(level(try render(1000, config, replayGain: -6)) + 6) < 0.1)
        #expect(abs(level(try render(1000, .off, replayGain: -6)) + 6) < 0.1)
    }

    @Test("полная громкость не клиппирует ни в одном пресете", arguments: EqualizerPreset.allCases)
    func noPresetClips(preset: EqualizerPreset) throws {
        let config = EqualizerConfig(isOn: true, gains: preset.gains)
        let tones = stride(from: 0.0, to: 9.96, by: 0.01).map { 20 * pow(2, $0) }
        let responses = tones.map { EqualizerBands.response(at: $0, gains: preset.gains) }
        let peak = try #require(responses.max())
        let loudest = tones[try #require(responses.firstIndex(of: peak))]
        #expect(level(try render(loudest, config, amplitude: 1), amplitude: 1) < 0.05)
    }

    @Test("включить и выключить на ходу: без щелчка, после выключения прежний сигнал")
    func switchingDoesNotClick() throws {
        let rock = EqualizerConfig(isOn: true, gains: EqualizerPreset.rock.gains)
        let half = Int(Self.sampleRate) / 2
        for frequency in [300.0, 1000, 5000] {
            let plain = steepest(try render(frequency, .off)[...])
            for (from, to) in [(rock, EqualizerConfig.off), (.off, rock)] {
                let output = try render(frequency, from) {
                    ReplayGainService.configure($0, equalizer: to, replayGain: 0)
                }
                #expect(steepest(output[(half - 2000)...]) < plain * 1.1)
                if to == .off { #expect(error(output.suffix(half / 2), frequency) < 1e-4) }
            }
        }
    }
}

// MARK: - Выход звука

#if os(iOS)
@Suite("Эквалайзер: выход звука")
struct AudioOutputTests {
    @Test("порт системы → выход", arguments: [
        (AVAudioSession.Port.builtInSpeaker, "Speaker", AudioOutput.Kind.speaker, "Динамик iPhone"),
        (.headphones, "Headphones", .headphones, "Наушники"),
        (.bluetoothA2DP, "AirPods Pro", .bluetooth, "AirPods Pro"),
        (.bluetoothHFP, "AirPods Pro", .bluetooth, "AirPods Pro"),
        (.airPlay, "Гостиная", .airPlay, "Гостиная"),
        (.carAudio, "BMW", .car, "BMW"),
    ])
    func portBecomesOutput(port: AVAudioSession.Port, name: String, kind: AudioOutput.Kind, shown: String) {
        let output = AudioOutput(port: port, name: name, deviceModel: "iPhone")
        #expect(output == AudioOutput(kind: kind, name: shown))
    }

    @Test("две одноимённые колонки настраиваются отдельно, звонок и музыка в одних наушниках вместе")
    func sameNameDifferentDevices() {
        func key(_ port: AVAudioSession.Port, _ uid: String) -> String {
            AudioOutput(port: port, name: "JBL Flip", uid: uid, deviceModel: "iPhone").key
        }
        #expect(key(.bluetoothA2DP, "AA:BB:CC:00:00:01-tacl") != key(.bluetoothA2DP, "AA:BB:CC:00:00:02-tacl"))
        #expect(key(.bluetoothA2DP, "AA:BB:CC:00:00:01-tacl") == key(.bluetoothHFP, "AA:BB:CC:00:00:01-tsco"))
        #expect(key(.airPlay, "дом-1") != key(.airPlay, "дом-2"))
        // Переименовали: настройка едет следом.
        #expect(AudioOutput(kind: .bluetooth, name: "AirPods", id: "AA").key == AudioOutput(kind: .bluetooth, name: "Мои", id: "AA").key)
        #expect(key(.builtInSpeaker, "Speaker") == key(.builtInSpeaker, "Динамик"))
    }

    @Test("одно имя у разных типов: настройки не общие")
    func keyHoldsKindAndName() {
        #expect(AudioOutput(kind: .airPlay, name: "Дом").key != AudioOutput(kind: .bluetooth, name: "Дом").key)
    }
}
#endif
