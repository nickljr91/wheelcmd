//
//  RecordingHistoryManager.swift
//  wheelcmd
//
//  Keeps the last 5 screen recordings in a cache dir with a JSON index.
//  Mirrors ScreenshotHistoryManager.
//

import AppKit
import AVFoundation
import Combine

struct RecordingHistoryEntry: Codable, Identifiable {
    let id: UUID
    let cacheFileName: String       // "{UUID}.mov"
    let originalFileName: String
    let date: Date
    let duration: Double            // seconds
    let width: Int
    let height: Int
}

@MainActor
final class RecordingHistoryManager: ObservableObject {
    static let shared = RecordingHistoryManager()

    @Published private(set) var entries: [RecordingHistoryEntry] = []

    private static let maxEntries = 5
    private let cacheDir: URL
    private let indexURL: URL
    private var thumbnailCache: [UUID: NSImage] = [:]

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        // Legacy "SmartWheel" folder name is kept so existing installs' support dir is reused. Do not change.
        let dir = base.appendingPathComponent("SmartWheel/RecordingCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.cacheDir = dir
        self.indexURL = dir.appendingPathComponent("recording-history.json")
        load()
    }

    // MARK: - Public API

    func fileURL(for entry: RecordingHistoryEntry) -> URL {
        cacheDir.appendingPathComponent(entry.cacheFileName)
    }

    /// Archive a finished recording. `videoURL` is the (still-present) temp file.
    func record(videoURL: URL, fileName: String) async {
        let cacheName = "\(UUID().uuidString).mov"
        let dest = cacheDir.appendingPathComponent(cacheName)
        do {
            try FileManager.default.copyItem(at: videoURL, to: dest)
        } catch {
            print("RecordingHistory: failed to cache recording — \(error.localizedDescription)")
            return
        }

        let (duration, size) = await Self.metadata(for: dest)
        let entry = RecordingHistoryEntry(
            id: UUID(),
            cacheFileName: cacheName,
            originalFileName: fileName,
            date: Date(),
            duration: duration,
            width: Int(size.width),
            height: Int(size.height)
        )
        entries.insert(entry, at: 0)
        trim()
        save()
    }

    /// First-frame thumbnail (generated + cached in memory).
    func thumbnail(for entry: RecordingHistoryEntry) async -> NSImage? {
        if let cached = thumbnailCache[entry.id] { return cached }
        guard let image = await Self.thumbnail(for: fileURL(for: entry), duration: entry.duration) else { return nil }
        thumbnailCache[entry.id] = image
        return image
    }

    func remove(_ entry: RecordingHistoryEntry) {
        try? FileManager.default.removeItem(at: fileURL(for: entry))
        thumbnailCache[entry.id] = nil
        entries.removeAll { $0.id == entry.id }
        save()
    }

    func clearAll() {
        for entry in entries { try? FileManager.default.removeItem(at: fileURL(for: entry)) }
        thumbnailCache.removeAll()
        entries.removeAll()
        save()
    }

    /// Copy a cached recording out to the configured destination folder.
    @discardableResult
    func saveToConfiguredFolder(_ entry: RecordingHistoryEntry) -> URL? {
        let folder = AppSettings.shared.recordingSaveFolderEffective
        let expanded = folder.isEmpty
            ? (FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first?.path ?? NSTemporaryDirectory())
            : (folder as NSString).expandingTildeInPath
        try? FileManager.default.createDirectory(atPath: expanded, withIntermediateDirectories: true)
        let dest = RecordingFileNaming.uniqueURL(folder: expanded, fileName: entry.originalFileName)
        do {
            try FileManager.default.copyItem(at: fileURL(for: entry), to: dest)
            return dest
        } catch {
            print("RecordingHistory: save failed — \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - Persistence

    private func trim() {
        while entries.count > Self.maxEntries {
            let dropped = entries.removeLast()
            try? FileManager.default.removeItem(at: fileURL(for: dropped))
            thumbnailCache[dropped.id] = nil
        }
    }

    private func load() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? decoder.decode([RecordingHistoryEntry].self, from: data) else { return }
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

    // MARK: - AVFoundation helpers

    private static func metadata(for url: URL) async -> (Double, CGSize) {
        let asset = AVURLAsset(url: url)
        var seconds = 0.0
        var size = CGSize.zero
        if let duration = try? await asset.load(.duration) {
            seconds = CMTimeGetSeconds(duration)
            if seconds.isNaN || seconds.isInfinite { seconds = 0 }
        }
        if let track = try? await asset.loadTracks(withMediaType: .video).first,
           let natural = try? await track.load(.naturalSize) {
            size = natural
        }
        return (seconds, size)
    }

    private static func thumbnail(for url: URL, duration: Double) async -> NSImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        let at = CMTime(seconds: min(1.0, max(0, duration / 2)), preferredTimescale: 600)
        guard let result = try? await generator.image(at: at) else { return nil }
        return NSImage(cgImage: result.image, size: .zero)
    }
}

/// Shared de-duplicating "name (n).ext" filename resolver for recording output.
enum RecordingFileNaming {
    static func uniqueURL(folder: String, fileName: String) -> URL {
        let fm = FileManager.default
        let base = URL(fileURLWithPath: folder).appendingPathComponent(fileName)
        guard fm.fileExists(atPath: base.path) else { return base }
        let ext = base.pathExtension
        let stem = base.deletingPathExtension().lastPathComponent
        var n = 2
        while true {
            let candidate = URL(fileURLWithPath: folder)
                .appendingPathComponent("\(stem) (\(n)).\(ext)")
            if !fm.fileExists(atPath: candidate.path) { return candidate }
            n += 1
        }
    }
}
