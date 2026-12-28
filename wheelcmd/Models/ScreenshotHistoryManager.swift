//
//  ScreenshotHistoryManager.swift
//  wheelcmd
//
//  Keeps an archive of the last N captured screenshots. Every capture is copied into a
//  private cache in Application Support the moment it's taken (before the preview moves or
//  deletes the temp file), so the archive is a reliable safety net regardless of whether the
//  user saves or discards the shot. Persists across launches via a small JSON index.
//

import AppKit
import Foundation
import Combine

struct ScreenshotHistoryEntry: Codable, Identifiable {
    let id: UUID
    let cacheFileName: String
    let originalFileName: String
    let date: Date
    let width: Int
    let height: Int
}

@MainActor
final class ScreenshotHistoryManager: ObservableObject {
    static let shared = ScreenshotHistoryManager()

    private static let maxEntries = 10

    @Published private(set) var entries: [ScreenshotHistoryEntry] = []

    private let cacheDir: URL
    private let indexURL: URL

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        // Legacy "SmartWheel" folder name is kept so existing installs' cached screenshots survive the wheelcmd rename. Do not change.
        let dir = base.appendingPathComponent("SmartWheel/ScreenshotCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.cacheDir = dir
        self.indexURL = dir.appendingPathComponent("screenshot-history.json")
        load()
    }

    // MARK: - Public API

    func fileURL(for entry: ScreenshotHistoryEntry) -> URL {
        cacheDir.appendingPathComponent(entry.cacheFileName)
    }

    func image(for entry: ScreenshotHistoryEntry) -> NSImage? {
        NSImage(contentsOf: fileURL(for: entry))
    }

    /// Archive a freshly captured screenshot. `imageURL` is the (still-present) temp file.
    func record(imageURL: URL, fileName: String) {
        let cacheName = "\(UUID().uuidString).png"
        let dest = cacheDir.appendingPathComponent(cacheName)
        do {
            try FileManager.default.copyItem(at: imageURL, to: dest)
        } catch {
            print("ScreenshotHistory: failed to cache capture — \(error.localizedDescription)")
            return
        }

        let size = NSImage(contentsOf: dest)?.pixelSize ?? .zero
        let entry = ScreenshotHistoryEntry(
            id: UUID(),
            cacheFileName: cacheName,
            originalFileName: fileName,
            date: Date(),
            width: Int(size.width),
            height: Int(size.height)
        )
        entries.insert(entry, at: 0)
        trim()
        save()
    }

    func remove(_ entry: ScreenshotHistoryEntry) {
        try? FileManager.default.removeItem(at: fileURL(for: entry))
        entries.removeAll { $0.id == entry.id }
        save()
    }

    func clearAll() {
        for entry in entries { try? FileManager.default.removeItem(at: fileURL(for: entry)) }
        entries.removeAll()
        save()
    }

    /// Copy a cached screenshot into the user's configured save folder (de-duping the name).
    @discardableResult
    func saveToConfiguredFolder(_ entry: ScreenshotHistoryEntry) -> URL? {
        let folder = (AppSettings.shared.screenshotSaveFolder as NSString).expandingTildeInPath
        let fm = FileManager.default
        try? fm.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let dest = uniqueDestination(folder: folder, fileName: entry.originalFileName)
        do {
            try fm.copyItem(at: fileURL(for: entry), to: dest)
            return dest
        } catch {
            print("ScreenshotHistory: failed to save to folder — \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - Helpers

    private func trim() {
        while entries.count > Self.maxEntries {
            let dropped = entries.removeLast()
            try? FileManager.default.removeItem(at: fileURL(for: dropped))
        }
    }

    /// Append " (n)" before the extension if the destination already exists.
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

    private func load() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? decoder.decode([ScreenshotHistoryEntry].self, from: data) else { return }
        // Drop entries whose cache file no longer exists.
        entries = decoded.filter { FileManager.default.fileExists(atPath: fileURL(for: $0).path) }
        if entries.count != decoded.count { save() }
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(entries) else { return }
        try? data.write(to: indexURL)
    }
}

private extension NSImage {
    /// Native pixel dimensions from the largest bitmap rep (falls back to point size).
    var pixelSize: CGSize {
        let bitmaps = representations.compactMap { $0 as? NSBitmapImageRep }
        if let rep = bitmaps.max(by: { $0.pixelsWide < $1.pixelsWide }) {
            return CGSize(width: rep.pixelsWide, height: rep.pixelsHigh)
        }
        return size
    }
}
