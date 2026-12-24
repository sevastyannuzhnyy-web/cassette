// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation
#if os(iOS)
import AVFAudio
import UIKit
#else
import CoreAudio
#endif

/// Where the sound comes out. The equalizer keeps a separate curve for each.
nonisolated struct AudioOutput: Equatable, Sendable {
    enum Kind: String, Sendable {
        case speaker, headphones, usb, bluetooth, airPlay, car, display, other
    }

    let kind: Kind
    let name: String

    var key: String { "\(kind.rawValue)|\(name)" }

    var systemImage: String {
        switch kind {
        case .speaker, .other: "speaker.wave.2"
        case .headphones, .usb: "headphones"
        case .bluetooth where name.contains("AirPods Max"): "airpodsmax"
        case .bluetooth where name.contains("AirPods Pro"): "airpodspro"
        case .bluetooth where name.contains("AirPods"): "airpods"
        case .bluetooth: "headphones"
        case .airPlay: "airplay.audio"
        case .car: "car"
        case .display: "tv"
        }
    }

    /// The current output, then every new one. Read off the main thread: the system answers through IPC.
    static func updates() -> AsyncStream<AudioOutput> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let watch = Task.detached {
                for await _ in changes() {
                    if let output = await current() { continuation.yield(output) }
                }
            }
            continuation.onTermination = { _ in watch.cancel() }
        }
    }
}

#if os(iOS)
nonisolated extension AudioOutput {
    /// `deviceModel`: «iPhone» or «iPad», the name of the built-in speaker.
    init(port: AVAudioSession.Port, name: String, deviceModel: String) {
        switch port {
        // The system names these two in its own language, and the key must survive a change of language.
        case .builtInSpeaker, .builtInReceiver: self.init(kind: .speaker, name: "Динамик \(deviceModel)")
        case .headphones, .lineOut: self.init(kind: .headphones, name: "Наушники")
        case .usbAudio: self.init(kind: .usb, name: name)
        case .bluetoothA2DP, .bluetoothHFP, .bluetoothLE: self.init(kind: .bluetooth, name: name)
        case .airPlay: self.init(kind: .airPlay, name: name)
        case .carAudio: self.init(kind: .car, name: name)
        case .HDMI, .displayPort: self.init(kind: .display, name: name)
        default: self.init(kind: .other, name: name)
        }
    }

    /// Nil while the route is being rebuilt and has no outputs.
    static func current() async -> AudioOutput? {
        guard let port = AVAudioSession.sharedInstance().currentRoute.outputs.first else { return nil }
        return AudioOutput(port: port.portType, name: port.portName, deviceModel: await UIDevice.current.model)
    }

    /// One element at once, then one per route change.
    private static func changes() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let observer = NotificationCenter.default.addObserver(
                forName: AVAudioSession.routeChangeNotification, object: nil, queue: nil
            ) { _ in continuation.yield() }
            continuation.yield()
            nonisolated(unsafe) let token = observer
            continuation.onTermination = { _ in NotificationCenter.default.removeObserver(token) }
        }
    }
}
#else
nonisolated extension AudioOutput {
    static func current() async -> AudioOutput? {
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard let device: AudioObjectID = read(kAudioHardwarePropertyDefaultOutputDevice, of: system, default: 0),
              device != kAudioObjectUnknown,
              let name: Unmanaged<CFString>? = read(kAudioObjectPropertyName, of: device, default: nil),
              let name = name?.takeRetainedValue() else { return nil }
        let transport: UInt32 = read(kAudioDevicePropertyTransportType, of: device, default: 0) ?? 0
        let source: UInt32 = read(kAudioDevicePropertyDataSource, of: device,
                                  scope: kAudioObjectPropertyScopeOutput, default: 0) ?? 0
        return AudioOutput(transport: transport, source: source, name: name as String)
    }

    init(transport: UInt32, source: UInt32, name: String) {
        let headphones: UInt32 = 0x6864_706E // 'hdpn'
        let kind: Kind = switch transport {
        case kAudioDeviceTransportTypeBuiltIn: source == headphones ? .headphones : .speaker
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: .bluetooth
        case kAudioDeviceTransportTypeAirPlay: .airPlay
        case kAudioDeviceTransportTypeUSB: .usb
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: .display
        default: .other
        }
        self.init(kind: kind, name: name)
    }

    private static func read<Value: BitwiseCopyable>(
        _ selector: AudioObjectPropertySelector, of object: AudioObjectID,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, default value: Value
    ) -> Value? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var value = value
        var size = UInt32(MemoryLayout<Value>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    /// One element at once, then one per change of the default output, which is the one the player uses.
    private static func changes() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
            )
            let system = AudioObjectID(kAudioObjectSystemObject)
            let listener: AudioObjectPropertyListenerBlock = { _, _ in continuation.yield() }
            AudioObjectAddPropertyListenerBlock(system, &address, nil, listener)
            continuation.yield()
            nonisolated(unsafe) let block = listener
            continuation.onTermination = { [address] _ in
                var address = address
                AudioObjectRemovePropertyListenerBlock(system, &address, nil, block)
            }
        }
    }
}
#endif
