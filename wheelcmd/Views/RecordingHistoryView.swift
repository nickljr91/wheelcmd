//
//  RecordingHistoryView.swift
//  wheelcmd
//
//  Floating grid of the last 5 recordings with copy / save / reveal / remove.
//  Mirrors ScreenshotHistoryView.
//

import SwiftUI

struct RecordingHistoryView: View {
    @ObservedObject private var manager = RecordingHistoryManager.shared

    private let columns = [GridItem(.adaptive(minimum: 220, maximum: 260), spacing: 16)]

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
                            RecordingHistoryItem(entry: entry)
                        }
                    }
                    .padding(16)
                }
            }
        }
        .frame(minWidth: 480, minHeight: 340)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
        HStack {
            Text("Recent Recordings").font(.system(size: 15, weight: .semibold))
            Spacer()
            if !manager.entries.isEmpty {
                Button("Clear All") { manager.clearAll() }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "video.slash").font(.system(size: 34)).foregroundStyle(.secondary)
            Text("No recordings yet").foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct RecordingHistoryItem: View {
    let entry: RecordingHistoryEntry
    @ObservedObject private var manager = RecordingHistoryManager.shared
    @State private var thumbnail: NSImage?
    @State private var copied = false

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                if let thumbnail {
                    Image(nsImage: thumbnail).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Rectangle().fill(Color.black.opacity(0.5))
                }
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 32)).foregroundStyle(.white.opacity(0.9)).shadow(radius: 5)
            }
            .frame(height: 128)
            .frame(maxWidth: .infinity)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(alignment: .bottomTrailing) {
                Text(Self.format(entry.duration))
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(Capsule().fill(.black.opacity(0.6)))
                    .padding(6)
            }

            actionBar
        }
        .task {
            thumbnail = await manager.thumbnail(for: entry)
        }
    }

    private var actionBar: some View {
        HStack(spacing: 10) {
            iconButton(copied ? "checkmark" : "doc.on.doc", help: "Copy") {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.writeObjects([manager.fileURL(for: entry) as NSURL])
                withAnimation { copied = true }
                Task { try? await Task.sleep(nanoseconds: 1_100_000_000); withAnimation { copied = false } }
            }
            iconButton("square.and.arrow.down", help: "Save to folder") {
                manager.saveToConfiguredFolder(entry)
            }
            iconButton("folder", help: "Reveal in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([manager.fileURL(for: entry)])
            }
            iconButton("scissors", help: "Edit") {
                RecordingEditorController.shared.present(
                    url: manager.fileURL(for: entry),
                    suggestedName: entry.originalFileName,
                    destinationFolder: AppSettings.shared.recordingSaveFolderEffective
                )
            }
            iconButton("trash", help: "Remove", destructive: true) {
                manager.remove(entry)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.ultraThinMaterial)
        .clipShape(Capsule())
    }

    private func iconButton(_ icon: String, help: String, destructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(destructive ? Color.red : Color.primary)
                .frame(width: 26, height: 22)
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private static func format(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
