//
//  RecentPicksStore.swift
//  wheelcmd
//
//  Frecency cache for the command palette's file-search mode: tracks which files/apps
//  the user has actually opened so they rank ahead of a merely-textual match, the same
//  way Spotlight/Raycast weight usage history. Persisted as JSON under the app's
//  Application Support folder (same "SmartWheel" dir + shape as ChatHistoryStore).
//

import Combine
import Foundation

struct RecentPick: Codable, Identifiable {
    var id: String { path }
    let path: String
    var name: String
    var isApp: Bool
    var pickCount: Int
    var lastPickedAt: Date
}

@MainActor
final class RecentPicksStore: ObservableObject {
    static let shared = RecentPicksStore(fileURL: RecentPicksStore.defaultFileURL())

    @Published private(set) var picks: [RecentPick] = []

    private let fileURL: URL
    private let maxPicks = 200
    /// A pick this long ago contributes half its frequency weight to the frecency score.
    private let halfLife: TimeInterval = 7 * 24 * 60 * 60

    /// `fileURL` is injectable so tests can point at an isolated file instead of the
    /// real Application Support location the running app reads/writes.
    init(fileURL: URL) {
        self.fileURL = fileURL
        load()
    }

    private static func defaultFileURL() -> URL {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = base.appendingPathComponent("SmartWheel", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("recent-picks.json")
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { picks = []; return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        picks = (try? decoder.decode([RecentPick].self, from: data)) ?? []
    }

    private func persist() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(picks) {
            try? data.write(to: fileURL)
        }
    }

    /// Upsert by path: bump the pick count and recency for a just-opened file/app.
    func recordPick(path: String, name: String, isApp: Bool) {
        let now = Date()
        if let index = picks.firstIndex(where: { $0.path == path }) {
            picks[index].pickCount += 1
            picks[index].lastPickedAt = now
            picks[index].name = name
        } else {
            picks.append(RecentPick(path: path, name: name, isApp: isApp, pickCount: 1, lastPickedAt: now))
        }
        if picks.count > maxPicks {
            // Evict the single lowest-frecency entry, not just the oldest, so a
            // frequently-picked item survives even when it wasn't opened most recently.
            if let worst = picks.enumerated().min(by: { frecency($0.element, now: now) < frecency($1.element, now: now) }) {
                picks.remove(at: worst.offset)
            }
        }
        persist()
    }

    /// A bounded score boost for ranking search results — combines pick frequency with
    /// an exponential recency decay (half-life above), capped so it can nudge but not
    /// override a strong textual match.
    func frecencyBoost(for path: String) -> Int {
        guard let pick = picks.first(where: { $0.path == path }) else { return 0 }
        return Int(min(300, frecency(pick, now: Date()) * 60))
    }

    private func frecency(_ pick: RecentPick, now: Date) -> Double {
        let age = max(0, now.timeIntervalSince(pick.lastPickedAt))
        let decay = pow(0.5, age / halfLife)
        return Double(pick.pickCount) * decay
    }
}
