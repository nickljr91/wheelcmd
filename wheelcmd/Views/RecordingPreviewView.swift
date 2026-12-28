//
//  RecordingPreviewView.swift
//  wheelcmd
//
//  Bottom-left slide-out card shown after a recording finishes: thumbnail with a
//  play glyph + duration, and copy / edit / save / discard quick actions.
//  Mirrors ScreenshotPreviewView.
//

import SwiftUI

struct RecordingPreviewView: View {
    let thumbnail: NSImage?
    let durationText: String
    let onCopy: () -> Void
    let onSave: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onHoverChange: (Bool) -> Void

    @State private var isHovering = false
    @State private var flashed: String?

    var body: some View {
        VStack(spacing: 0) {
            thumb
            if isHovering {
                actionBar.transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(width: 320, height: 200)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(.white.opacity(0.12), lineWidth: 1))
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

    private var thumb: some View {
        ZStack {
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Rectangle().fill(Color.black.opacity(0.6))
            }
            // Play glyph
            Image(systemName: "play.circle.fill")
                .font(.system(size: 40))
                .foregroundStyle(.white.opacity(0.9))
                .shadow(radius: 6)
        }
        .frame(width: 304, height: 150)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            Text(durationText)
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 6).padding(.vertical, 3)
                .background(Capsule().fill(.black.opacity(0.6)))
                .padding(8)
        }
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
        .padding(.horizontal, 8)
        .padding(.top, 8)
    }

    private var actionBar: some View {
        HStack(spacing: 6) {
            actionButton(id: "copy", icon: "doc.on.doc", label: "Copy", help: "Copy video to clipboard") {
                onCopy(); flash("copy")
            }
            actionButton(id: "save", icon: "square.and.arrow.down", label: "Save", help: "Save to folder", action: onSave)
            actionButton(id: "edit", icon: "scissors", label: "Edit", help: "Trim / speed", action: onEdit)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private func actionButton(id: String, icon: String, label: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: flashed == id ? "checkmark" : icon)
                    .font(.system(size: 15, weight: .medium))
                Text(label).font(.system(size: 10, weight: .medium))
            }
            .frame(width: 88, height: 40)
            .foregroundStyle(.primary)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.primary.opacity(0.06)))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func flash(_ id: String) {
        withAnimation { flashed = id }
        Task {
            try? await Task.sleep(nanoseconds: 1_100_000_000)
            if flashed == id { withAnimation { flashed = nil } }
        }
    }
}
