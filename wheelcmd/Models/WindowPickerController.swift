//
//  WindowPickerController.swift
//  wheelcmd
//
//  Shows the hover-to-pick window overlay on a screen and returns the chosen
//  window's CGWindowID. Converts SCWindow frames (global, top-left) into the
//  overlay's screen-local, top-left coordinate space.
//

import AppKit
import ScreenCaptureKit

@MainActor
final class WindowPickerController {
    static let shared = WindowPickerController()

    private var panel: ScrollOverlayPanel?

    func present(on screen: NSScreen?, onPick: @escaping (CGWindowID) -> Void, onCancel: @escaping () -> Void) {
        dismiss()
        guard let screen else { onCancel(); return }

        Task {
            let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let ourBundle = Bundle.main.bundleIdentifier

            // Convert global (top-left) CG frames into this screen's local top-left space.
            let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
            let topCGy = primaryHeight - screen.frame.maxY   // CG y of the screen's top edge
            let leftX = screen.frame.minX
            let bounds = CGRect(x: 0, y: 0, width: screen.frame.width, height: screen.frame.height)

            let windows: [PickableWindow] = (content?.windows ?? []).compactMap { w in
                guard w.isOnScreen, w.windowLayer == 0,
                      w.frame.width > 40, w.frame.height > 40,
                      w.owningApplication?.bundleIdentifier != ourBundle else { return nil }
                let local = CGRect(x: w.frame.minX - leftX, y: w.frame.minY - topCGy,
                                   width: w.frame.width, height: w.frame.height)
                guard local.intersects(bounds) else { return nil }
                let title = (w.title?.isEmpty == false ? w.title! : nil)
                    ?? w.owningApplication?.applicationName ?? "Window"
                return PickableWindow(id: w.windowID, rect: local, title: title)
            }

            guard !windows.isEmpty else { onCancel(); return }

            let panel = ScrollOverlayPanel(frame: screen.frame, interactive: true)
            let view = WindowPickerView(
                windows: windows,
                onPick: { [weak self] id in self?.dismiss(); onPick(id) },
                onCancel: { [weak self] in self?.dismiss(); onCancel() }
            )
            panel.setContent(view)
            self.panel = panel
            panel.present(makeKey: true)
        }
    }

    func dismiss() {
        panel?.orderOut(nil)
        panel = nil
    }
}
