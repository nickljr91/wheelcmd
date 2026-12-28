//
//  ScreenshotSound.swift
//  wheelcmd
//
//  Plays the camera-shutter sound when a screenshot is captured. We capture silently
//  (screencapture -x / ScreenCaptureKit), so we play the system "Grab" sound ourselves —
//  giving every capture path (full screen, window, selection, scrolling) a consistent click.
//

import AppKit

enum ScreenshotSound {
    /// Authentic macOS capture sounds, in order of preference, with a stock fallback.
    private static let candidatePaths = [
        "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Grab.aif",
        "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Shutter.aif",
        "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Screen Capture.aif",
    ]

    private static let shutter: NSSound? = {
        for path in candidatePaths where FileManager.default.fileExists(atPath: path) {
            if let sound = NSSound(contentsOfFile: path, byReference: true) { return sound }
        }
        return NSSound(named: "Pop") // last-resort stock sound
    }()

    /// Play the shutter. Safe to call from any thread / actor.
    static func playShutter() {
        DispatchQueue.main.async {
            guard let shutter else { return }
            if shutter.isPlaying { shutter.stop() } // allow rapid re-triggers
            shutter.play()
        }
    }
}
