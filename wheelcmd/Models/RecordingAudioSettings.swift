//
//  RecordingAudioSettings.swift
//  wheelcmd
//
//  Holds the chosen microphone input device for recordings. (System audio is
//  captured from the current default output — macOS has no per-device system
//  capture — so only the mic is selectable.)
//

import AVFoundation
import Combine

@MainActor
final class RecordingAudioSettings: ObservableObject {
    static let shared = RecordingAudioSettings()

    /// Selected microphone `uniqueID`; nil = system default input.
    @Published var micDeviceUID: String?

    /// Available microphone input devices as (uniqueID, display name).
    func micDevices() -> [(uid: String, name: String)] {
        let session = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone],
            mediaType: .audio,
            position: .unspecified
        )
        return session.devices.map { ($0.uniqueID, $0.localizedName) }
    }

    /// The AVCaptureDevice to record from (selected, else system default).
    func resolvedMicDevice() -> AVCaptureDevice? {
        if let uid = micDeviceUID, let device = AVCaptureDevice(uniqueID: uid) {
            return device
        }
        return AVCaptureDevice.default(for: .audio)
    }

    var selectedMicName: String {
        if let uid = micDeviceUID, let device = AVCaptureDevice(uniqueID: uid) {
            return device.localizedName
        }
        return "Default"
    }
}
