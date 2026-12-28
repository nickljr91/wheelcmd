//
//  RecordingSound.swift
//  wheelcmd
//
//  A soft "boop" played during the pre-recording countdown (instead of the
//  screenshot shutter). Mirrors ScreenshotSound's load/play approach.
//

import AppKit

enum RecordingSound {
    /// Soft, short system sounds preferred in order, with a stock fallback.
    private static let candidatePaths = [
        "/System/Library/Sounds/Pop.aiff",
        "/System/Library/Sounds/Tink.aiff",
        "/System/Library/Sounds/Bottle.aiff",
    ]

    private static let boop: NSSound? = {
        for path in candidatePaths where FileManager.default.fileExists(atPath: path) {
            if let sound = NSSound(contentsOfFile: path, byReference: true) { return sound }
        }
        return NSSound(named: "Pop")
    }()

    /// Play the countdown boop. Safe to call from any thread / actor.
    static func playBoop() {
        DispatchQueue.main.async {
            guard let boop else { return }
            if boop.isPlaying { boop.stop() }
            boop.play()
        }
    }
}
