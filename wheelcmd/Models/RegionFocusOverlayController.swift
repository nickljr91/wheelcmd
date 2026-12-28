//
//  RegionFocusOverlayController.swift
//  wheelcmd
//
//  Owns the click-through dim/focus overlay shown around a free-size recording
//  region for the duration of the countdown + recording.
//

import AppKit
import SwiftUI

@MainActor
final class RegionFocusOverlayController {
    static let shared = RegionFocusOverlayController()

    private var panel: ScrollOverlayPanel?

    func show(rect: CGRect, on screen: NSScreen?) {
        dismiss()
        guard let screen else { return }
        let panel = ScrollOverlayPanel(frame: screen.frame, interactive: false)
        panel.setContent(RegionFocusOverlayView(rect: rect))
        panel.present(makeKey: false)
        self.panel = panel
    }

    func dismiss() {
        panel?.orderOut(nil)
        panel = nil
    }
}
