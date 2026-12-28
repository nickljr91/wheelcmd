//
//  ScreenshotPreviewView.swift
//  wheelcmd
//
//  The thumbnail card that slides out from the bottom-left after a capture.
//  Hover reveals quick actions: copy, save, delete, and open in the markup editor.
//

import SwiftUI

struct ScreenshotPreviewView: View {
    let image: NSImage
    let onCopy: () -> Void
    let onPopCopy: () -> Void
    let onSave: () -> Void
    let onDelete: () -> Void
    let onEdit: () -> Void
    let onHoverChange: (Bool) -> Void

    @State private var isHovering = false
    /// Which action most recently flashed a confirmation checkmark.
    @State private var flashed: String?
    /// The capture is copied to the clipboard automatically (see ScreenshotPreviewManager);
    /// this badge is the confirmation, shown briefly when the preview appears.
    @State private var showCopiedBadge = true

    var body: some View {
        VStack(spacing: 0) {
            thumbnail
                .overlay(alignment: .topTrailing) {
                    if isHovering {
                        Button(action: onDelete) {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(5)
                                .background(Circle().fill(.black.opacity(0.55)))
                        }
                        .buttonStyle(.plain)
                        .padding(6)
                        .help("Discard")
                    }
                }
                .overlay(alignment: .topLeading) {
                    if showCopiedBadge {
                        Label("Copied to clipboard", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(.black.opacity(0.6)))
                            .padding(6)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .onAppear {
                    Task {
                        try? await Task.sleep(nanoseconds: 1_600_000_000)
                        withAnimation { showCopiedBadge = false }
                    }
                }

            if isHovering {
                actionBar
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(width: 300, height: 188)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.regularMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.white.opacity(0.12), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 16, y: 8)
        .animation(.spring(response: 0.28, dampingFraction: 0.8), value: isHovering)
        .onHover { hovering in
            isHovering = hovering
            onHoverChange(hovering)
        }
        .onTapGesture(perform: onEdit)
        .padding(8)
    }

    private var thumbnail: some View {
        Image(nsImage: image)
            .resizable()
            .aspectRatio(contentMode: .fill)
            .frame(width: 284, height: 134)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.horizontal, 8)
            .padding(.top, 8)
    }

    private var actionBar: some View {
        HStack(spacing: 6) {
            actionButton(id: "copy", icon: "doc.on.doc", label: "Copy",
                         help: "Copy to clipboard") {
                onCopy(); flash("copy")
            }
            actionButton(id: "pop", icon: "wand.and.stars", label: "Pop",
                         help: "Add rounded corners + shadow, then copy") {
                onPopCopy(); flash("pop")
            }
            actionButton(id: "save", icon: "square.and.arrow.down", label: "Save",
                         help: "Save to folder", action: onSave)
            actionButton(id: "edit", icon: "pencil.tip.crop.circle", label: "Edit",
                         help: "Open markup editor", action: onEdit)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private func actionButton(id: String,
                              icon: String,
                              label: String,
                              help: String,
                              action: @escaping () -> Void) -> some View {
        let isFlashed = flashed == id
        return Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: isFlashed ? "checkmark" : icon)
                    .font(.system(size: 14, weight: .medium))
                    .frame(height: 16)
                Text(label)
                    .font(.system(size: 9))
            }
            .foregroundStyle(isFlashed ? Color.green : Color.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.primary.opacity(0.06))
            )
        }
        .buttonStyle(.plain)
        .help(help)
    }

    /// Briefly swap an action's icon for a checkmark to confirm it fired.
    private func flash(_ id: String) {
        withAnimation { flashed = id }
        Task {
            try? await Task.sleep(nanoseconds: 1_100_000_000)
            if flashed == id { withAnimation { flashed = nil } }
        }
    }
}
