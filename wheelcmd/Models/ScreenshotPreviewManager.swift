//
//  ScreenshotPreviewManager.swift
//  wheelcmd
//
//  Owns the post-capture experience: a thumbnail that slides out from the bottom-left
//  corner with quick actions (copy / save / delete / markup), plus the full markup editor.
//  Replaces the old "Screenshot Captured" notification.
//

import AppKit
import SwiftUI

// MARK: - Manager

@MainActor
final class ScreenshotPreviewManager {
    static let shared = ScreenshotPreviewManager()

    /// How long the preview lingers before auto-saving and sliding away.
    private static let autoDismissSeconds: TimeInterval = 8

    private var previewPanel: ScreenshotPreviewPanel?
    private var editorPanel: ScreenshotEditorPanel?
    private var autoDismissTask: Task<Void, Never>?

    /// State for the screenshot currently being previewed.
    private var imageURL: URL?
    private var destinationFolder: String?
    private var fileName: String?

    private init() {}

    /// Present the preview for a freshly captured screenshot living at `imageURL` (a temp file).
    /// - Parameters:
    ///   - destinationFolder: where the file is committed if the user chooses Save (or on timeout).
    ///   - fileName: the file name to use at the destination.
    ///   - openInEditor: skip the thumbnail and jump straight into the markup editor.
    func present(imageURL: URL, destinationFolder: String, fileName: String, openInEditor: Bool) async {
        // Replace any in-flight preview without losing the previous shot.
        finishPreviousPreview(saving: true)

        guard let image = NSImage(contentsOf: imageURL) else { return }

        // Archive every capture (the temp file still exists here, before it's moved/discarded).
        ScreenshotHistoryManager.shared.record(imageURL: imageURL, fileName: fileName)

        self.imageURL = imageURL
        self.destinationFolder = destinationFolder
        self.fileName = fileName

        // Default action: every capture is copied to the clipboard immediately, not
        // just when the user clicks the preview's Copy button — the preview's "Copied"
        // badge is what confirms it happened.
        copyToPasteboard(image)

        if openInEditor {
            openEditor(with: image)
            return
        }

        let panel = ScreenshotPreviewPanel(
            image: image,
            onCopy: { [weak self] in self?.copyToPasteboard(image) },
            onPopCopy: { [weak self] in self?.copyToPasteboard(ScreenshotPolish.apply(to: image)) },
            onSave: { [weak self] in self?.commitSave(); self?.dismissPreview(animated: true) },
            onDelete: { [weak self] in self?.discard(); self?.dismissPreview(animated: true) },
            onEdit: { [weak self] in
                guard let self else { return }
                self.cancelAutoDismiss()
                self.dismissPreview(animated: false)
                self.openEditor(with: image)
            },
            onHoverChange: { [weak self] hovering in
                if hovering { self?.cancelAutoDismiss() } else { self?.scheduleAutoDismiss() }
            }
        )
        previewPanel = panel
        panel.slideIn()
        scheduleAutoDismiss()
    }

    // MARK: Quick actions

    private func copyToPasteboard(_ image: NSImage) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([image])
        if let tiff = image.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            pb.setData(png, forType: .png)
        }
    }

    /// Move the temp capture to the configured destination folder.
    @discardableResult
    private func commitSave() -> URL? {
        guard let imageURL, let destinationFolder, let fileName else { return nil }
        let fm = FileManager.default
        try? fm.createDirectory(atPath: destinationFolder, withIntermediateDirectories: true)
        let destURL = uniqueDestination(folder: destinationFolder, fileName: fileName)
        do {
            if fm.fileExists(atPath: imageURL.path) {
                try fm.moveItem(at: imageURL, to: destURL)
            }
            self.imageURL = destURL
            return destURL
        } catch {
            print("Failed to save screenshot: \(error.localizedDescription)")
            return nil
        }
    }

    /// Write flattened editor output (PNG) to the destination folder.
    @discardableResult
    private func saveFlattened(_ image: NSImage) -> URL? {
        guard let destinationFolder, let fileName,
              let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return nil }
        let fm = FileManager.default
        try? fm.createDirectory(atPath: destinationFolder, withIntermediateDirectories: true)
        let destURL = uniqueDestination(folder: destinationFolder, fileName: fileName)
        do {
            try png.write(to: destURL)
            return destURL
        } catch {
            print("Failed to save edited screenshot: \(error.localizedDescription)")
            return nil
        }
    }

    private func discard() {
        guard let imageURL else { return }
        try? FileManager.default.removeItem(at: imageURL)
        self.imageURL = nil
    }

    /// Avoid clobbering an existing file by appending " (n)" before the extension.
    private func uniqueDestination(folder: String, fileName: String) -> URL {
        let base = URL(fileURLWithPath: folder).appendingPathComponent(fileName)
        let fm = FileManager.default
        guard fm.fileExists(atPath: base.path) else { return base }
        let ext = base.pathExtension
        let stem = base.deletingPathExtension().lastPathComponent
        var n = 1
        while true {
            let candidate = URL(fileURLWithPath: folder)
                .appendingPathComponent("\(stem) (\(n))")
                .appendingPathExtension(ext)
            if !fm.fileExists(atPath: candidate.path) { return candidate }
            n += 1
        }
    }

    // MARK: Auto-dismiss

    private func scheduleAutoDismiss() {
        cancelAutoDismiss()
        autoDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.autoDismissSeconds * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            // Default action: keep the shot (save to destination), then slide away.
            self.commitSave()
            self.dismissPreview(animated: true)
        }
    }

    private func cancelAutoDismiss() {
        autoDismissTask?.cancel()
        autoDismissTask = nil
    }

    private func dismissPreview(animated: Bool) {
        cancelAutoDismiss()
        previewPanel?.slideOut(animated: animated)
        previewPanel = nil
    }

    /// When a new screenshot arrives while one is still showing, don't lose the old one.
    private func finishPreviousPreview(saving: Bool) {
        guard previewPanel != nil || editorPanel != nil else { return }
        if saving { commitSave() }
        dismissPreview(animated: false)
        editorPanel?.close()
        editorPanel = nil
    }

    // MARK: Editor

    /// Open the markup editor for an arbitrary image (e.g. from the history archive).
    /// Save/Copy route to the configured save folder + pasteboard.
    func editImage(_ image: NSImage, fileName: String) {
        finishPreviousPreview(saving: true)
        self.imageURL = nil
        self.destinationFolder = (AppSettings.shared.screenshotSaveFolder as NSString).expandingTildeInPath
        self.fileName = fileName
        openEditor(with: image)
    }

    private func openEditor(with image: NSImage) {
        editorPanel?.close()
        let panel = ScreenshotEditorPanel(
            image: image,
            onSave: { [weak self] flattened in
                self?.saveFlattened(flattened)
                self?.discardTempIfNeeded()
                self?.closeEditor()
            },
            onCopy: { [weak self] flattened in self?.copyToPasteboard(flattened) },
            onClose: { [weak self] in
                self?.discardTempIfNeeded()
                self?.closeEditor()
            }
        )
        editorPanel = panel
        panel.present()
    }

    private func discardTempIfNeeded() {
        // If the temp file was never moved out, clean it up now that the editor produced output.
        guard let imageURL, imageURL.path.hasPrefix(NSTemporaryDirectory()) else { return }
        try? FileManager.default.removeItem(at: imageURL)
        self.imageURL = nil
    }

    private func closeEditor() {
        editorPanel?.close()
        editorPanel = nil
    }
}

// MARK: - Preview Panel (bottom-left, slides in/out)

final class ScreenshotPreviewPanel: NSPanel {
    private static let panelSize = CGSize(width: 300, height: 188)
    private static let margin: CGFloat = 20

    init(image: NSImage,
         onCopy: @escaping () -> Void,
         onPopCopy: @escaping () -> Void,
         onSave: @escaping () -> Void,
         onDelete: @escaping () -> Void,
         onEdit: @escaping () -> Void,
         onHoverChange: @escaping (Bool) -> Void) {

        let size = Self.panelSize
        // Start fully off-screen to the left so it can slide in.
        let rect = NSRect(x: -size.width - Self.margin, y: Self.margin, width: size.width, height: size.height)

        super.init(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.level = .floating
        self.backgroundColor = .clear
        self.isOpaque = false
        // No window shadow (ragged black outline on rounded transparent content); the
        // preview card draws its own .shadow.
        self.hasShadow = false
        self.isMovableByWindowBackground = false
        self.hidesOnDeactivate = false
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isReleasedWhenClosed = false

        let content = ScreenshotPreviewView(
            image: image,
            onCopy: onCopy,
            onPopCopy: onPopCopy,
            onSave: onSave,
            onDelete: onDelete,
            onEdit: onEdit,
            onHoverChange: onHoverChange
        )
        let hosting = NSHostingView(rootView: content)
        hosting.frame = self.contentRect(forFrameRect: self.frame)
        self.contentView = hosting
    }

    private func targetFrame() -> NSRect {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSRect(
            x: screen.minX + Self.margin,
            y: screen.minY + Self.margin,
            width: Self.panelSize.width,
            height: Self.panelSize.height
        )
    }

    func slideIn() {
        let target = targetFrame()
        // Begin just off the left edge of the destination, then glide in.
        var start = target
        start.origin.x = (NSScreen.main?.visibleFrame.minX ?? 0) - Self.panelSize.width - Self.margin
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
        off.origin.x = (NSScreen.main?.visibleFrame.minX ?? 0) - Self.panelSize.width - Self.margin
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.25
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            animator().setFrame(off, display: true)
        }, completionHandler: { [weak self] in
            self?.orderOut(nil)
        })
    }
}

// MARK: - Editor Panel (centered, key window)

final class ScreenshotEditorPanel: NSPanel {
    init(image: NSImage,
         onSave: @escaping (NSImage) -> Void,
         onCopy: @escaping (NSImage) -> Void,
         onClose: @escaping () -> Void) {

        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let width = min(1100, screen.width - 80)
        let height = min(760, screen.height - 80)
        let rect = NSRect(
            x: screen.midX - width / 2,
            y: screen.midY - height / 2,
            width: width,
            height: height
        )

        super.init(
            contentRect: rect,
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        self.title = "Edit Screenshot"
        self.titlebarAppearsTransparent = true
        self.level = .floating
        // Must stay false: when true, dragging anywhere on the content moves the window,
        // which fights the canvas draw gesture. The title bar still moves the window.
        self.isMovableByWindowBackground = false
        self.hidesOnDeactivate = false
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isReleasedWhenClosed = false

        let content = ScreenshotEditorView(
            image: image,
            onSave: onSave,
            onCopy: onCopy,
            onClose: onClose
        )
        let hosting = NSHostingView(rootView: content)
        hosting.frame = self.contentRect(forFrameRect: self.frame)
        self.contentView = hosting
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    func present() {
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
    }
}
