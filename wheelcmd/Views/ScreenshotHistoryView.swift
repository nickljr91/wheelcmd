//
//  ScreenshotHistoryView.swift
//  wheelcmd
//
//  Grid of the last N archived screenshots with quick actions.
//

import SwiftUI

struct ScreenshotHistoryView: View {
    @ObservedObject private var manager = ScreenshotHistoryManager.shared

    private let columns = [GridItem(.adaptive(minimum: 200, maximum: 240), spacing: 16)]

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if manager.entries.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(manager.entries) { entry in
                            ScreenshotHistoryItem(entry: entry)
                        }
                    }
                    .padding(16)
                }
            }
        }
        .frame(minWidth: 480, minHeight: 360)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
        HStack {
            Text("Recent Screenshots")
                .font(.headline)
            Text("\(manager.entries.count)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(Capsule().fill(.primary.opacity(0.08)))
            Spacer()
            Button(role: .destructive) {
                manager.clearAll()
            } label: {
                Label("Clear All", systemImage: "trash")
            }
            .disabled(manager.entries.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.tertiary)
            Text("No screenshots yet")
                .font(.headline)
                .foregroundStyle(.secondary)
            Text("Captures you take will appear here.")
                .font(.subheadline)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Item

private struct ScreenshotHistoryItem: View {
    let entry: ScreenshotHistoryEntry
    @ObservedObject private var manager = ScreenshotHistoryManager.shared

    @State private var isHovering = false
    @State private var copied = false

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .none
        f.timeStyle = .short
        return f
    }()
    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            thumbnail
            HStack(spacing: 4) {
                Text(Self.relativeFormatter.localizedString(for: entry.date, relativeTo: Date()))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(entry.width)×\(entry.height)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var thumbnail: some View {
        ZStack {
            if let image = manager.image(for: entry) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Color.primary.opacity(0.06)
            }
        }
        .frame(height: 120)
        .frame(maxWidth: .infinity)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(.primary.opacity(0.08), lineWidth: 1)
        )
        .overlay(alignment: .bottom) {
            if isHovering { actionBar }
        }
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .animation(.easeInOut(duration: 0.15), value: isHovering)
    }

    private var actionBar: some View {
        HStack(spacing: 10) {
            iconButton(copied ? "checkmark" : "doc.on.doc", help: "Copy") {
                copy(); withAnimation { copied = true }
            }
            iconButton("square.and.arrow.down", help: "Save to folder") {
                manager.saveToConfiguredFolder(entry)
            }
            iconButton("folder", help: "Reveal in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([manager.fileURL(for: entry)])
            }
            iconButton("pencil.tip.crop.circle", help: "Edit") {
                if let image = manager.image(for: entry) {
                    ScreenshotPreviewManager.shared.editImage(image, fileName: entry.originalFileName)
                }
            }
            iconButton("trash", help: "Remove", destructive: true) {
                manager.remove(entry)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.ultraThinMaterial)
        .clipShape(Capsule())
        .padding(8)
    }

    private func iconButton(_ systemName: String, help: String, destructive: Bool = false,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(destructive ? Color.red : Color.primary)
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func copy() {
        guard let image = manager.image(for: entry) else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([image])
        if let tiff = image.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            pb.setData(png, forType: .png)
        }
    }
}
