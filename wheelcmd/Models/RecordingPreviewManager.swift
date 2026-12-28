//
//  RecordingPreviewManager.swift
//  wheelcmd
//
//  Post-recording bottom-left preview card with copy / edit / save / discard and
//  an auto-save-then-dismiss timer. Mirrors ScreenshotPreviewManager.
//

import AppKit
import SwiftUI

@MainActor
final class RecordingPreviewManager {
    static let shared = RecordingPreviewManager()

    private var panel: RecordingPreviewPanel?
    private var tempURL: URL?          // the recording temp file (moved on save, deleted on discard)
    private var historyURL: URL?       // persistent cached copy (used for Copy)
    private var destinationFolder = ""
    private var fileName = ""
    private var autoDismissTask: Task<Void, Never>?

    private static let autoDismissSeconds: TimeInterval = 12

    func present(videoURL: URL, destinationFolder: String, fileName: String) async {
        // Archive first so every recording is retained even if the card is discarded.
        await RecordingHistoryManager.shared.record(videoURL: videoURL, fileName: fileName)

        self.tempURL = videoURL
        self.destinationFolder = destinationFolder
        self.fileName = fileName

        var thumbnail: NSImage?
        var durationText = "0:00"
        if let entry = RecordingHistoryManager.shared.entries.first {
            historyURL = RecordingHistoryManager.shared.fileURL(for: entry)
            thumbnail = await RecordingHistoryManager.shared.thumbnail(for: entry)
            durationText = Self.format(entry.duration)
        }

        dismiss(animated: false)
        let panel = RecordingPreviewPanel(
            thumbnail: thumbnail,
            durationText: durationText,
            onCopy: { [weak self] in self?.copyToPasteboard() },
            onSave: { [weak self] in self?.commitSave(); self?.dismiss(animated: true) },
            onEdit: { [weak self] in
                guard let self else { return }
                self.cancelAutoDismiss()
                self.dismiss(animated: false)
                self.editVideo()
            },
            onDelete: { [weak self] in self?.discard(); self?.dismiss(animated: true) },
            onHoverChange: { [weak self] hovering in
                if hovering { self?.cancelAutoDismiss() } else { self?.scheduleAutoDismiss() }
            }
        )
        self.panel = panel
        panel.slideIn()
        scheduleAutoDismiss()
    }

    // MARK: - Actions

    private func copyToPasteboard() {
        // Copy the persistent cached file so paste still works after the temp is gone.
        guard let url = historyURL ?? tempURL else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([url as NSURL])
    }

    @discardableResult
    private func commitSave() -> URL? {
        guard let tempURL, FileManager.default.fileExists(atPath: tempURL.path) else { return nil }
        let fm = FileManager.default
        try? fm.createDirectory(atPath: destinationFolder, withIntermediateDirectories: true)
        let dest = RecordingFileNaming.uniqueURL(folder: destinationFolder, fileName: fileName)
        do {
            try fm.moveItem(at: tempURL, to: dest)
            self.tempURL = nil
            return dest
        } catch {
            print("Recording save failed: \(error.localizedDescription)")
            return nil
        }
    }

    private func discard() {
        if let tempURL { try? FileManager.default.removeItem(at: tempURL) }
        tempURL = nil
    }

    private func editVideo() {
        // Prefer the persistent cached copy so the editor's source outlives the temp.
        guard let source = historyURL ?? tempURL else { return }
        RecordingEditorController.shared.present(url: source, suggestedName: fileName, destinationFolder: destinationFolder)
    }

    // MARK: - Auto-dismiss

    private func scheduleAutoDismiss() {
        cancelAutoDismiss()
        autoDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.autoDismissSeconds * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.commitSave()
            self.dismiss(animated: true)
        }
    }

    private func cancelAutoDismiss() {
        autoDismissTask?.cancel()
        autoDismissTask = nil
    }

    private func dismiss(animated: Bool) {
        cancelAutoDismiss()
        panel?.slideOut(animated: animated)
        panel = nil
    }

    private static func format(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

// MARK: - Preview panel (bottom-left slide)

final class RecordingPreviewPanel: NSPanel {
    private static let panelSize = CGSize(width: 320, height: 200)
    private static let margin: CGFloat = 20

    init(thumbnail: NSImage?,
         durationText: String,
         onCopy: @escaping () -> Void,
         onSave: @escaping () -> Void,
         onEdit: @escaping () -> Void,
         onDelete: @escaping () -> Void,
         onHoverChange: @escaping (Bool) -> Void) {
        let size = Self.panelSize
        super.init(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.level = .floating
        self.backgroundColor = .clear
        self.isOpaque = false
        self.hasShadow = false
        self.isMovableByWindowBackground = false
        self.hidesOnDeactivate = false
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isReleasedWhenClosed = false

        let view = RecordingPreviewView(
            thumbnail: thumbnail,
            durationText: durationText,
            onCopy: onCopy, onSave: onSave, onEdit: onEdit, onDelete: onDelete,
            onHoverChange: onHoverChange
        )
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.autoresizingMask = [.width, .height]
        self.contentView = hosting
    }

    override var canBecomeKey: Bool { false }

    private func targetFrame() -> NSRect {
        let visible = (ActionExecutorFactory.currentScreen ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSRect(x: visible.minX + Self.margin, y: visible.minY + Self.margin,
                      width: Self.panelSize.width, height: Self.panelSize.height)
    }

    func slideIn() {
        let target = targetFrame()
        var start = target
        start.origin.x = target.minX - Self.panelSize.width - Self.margin
        setFrame(start, display: false)
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.32
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().setFrame(target, display: true)
        }
    }

    func slideOut(animated: Bool) {
        guard animated else { orderOut(nil); return }
        var off = frame
        off.origin.x = frame.minX - Self.panelSize.width - Self.margin
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.25
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            animator().setFrame(off, display: true)
        }, completionHandler: { [weak self] in
            self?.orderOut(nil)
        })
    }
}
