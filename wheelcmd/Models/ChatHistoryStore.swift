//
//  ChatHistoryStore.swift
//  wheelcmd
//
//  Persists AI chat sessions to disk so users can revisit past prompts. Stored as
//  JSON under the app's Application Support folder (same "SmartWheel" dir as the rest
//  of the app's state). One record per session, capped at `maxSessions`.
//

import Foundation
import Combine

struct StoredChatMessage: Codable, Identifiable {
    enum Role: String, Codable { case user, assistant }
    var id = UUID()
    let role: Role
    let text: String
}

struct ChatSession: Codable, Identifiable {
    let id: UUID
    let createdAt: Date
    var updatedAt: Date
    var provider: String
    var messages: [StoredChatMessage]

    /// The first user prompt, used as the list title.
    var title: String {
        let firstPrompt = messages.first(where: { $0.role == .user })?
            .text.trimmingCharacters(in: .whitespacesAndNewlines)
        return (firstPrompt?.isEmpty == false) ? firstPrompt! : "Conversation"
    }
}

@MainActor
final class ChatHistoryStore: ObservableObject {
    static let shared = ChatHistoryStore()

    @Published private(set) var sessions: [ChatSession] = []

    private let fileURL: URL
    private let maxSessions = 100

    private init() {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = base.appendingPathComponent("SmartWheel", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fileURL = folder.appendingPathComponent("chat-history.json")
        load()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { sessions = []; return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        sessions = ((try? decoder.decode([ChatSession].self, from: data)) ?? [])
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    private func persist() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(sessions) {
            try? data.write(to: fileURL)
        }
    }

    /// Insert or update a session, keyed by id (so follow-ups update the same record).
    func upsert(_ session: ChatSession) {
        if let index = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[index] = session
        } else {
            sessions.insert(session, at: 0)
        }
        sessions.sort { $0.updatedAt > $1.updatedAt }
        if sessions.count > maxSessions {
            sessions = Array(sessions.prefix(maxSessions))
        }
        persist()
    }

    func delete(_ id: UUID) {
        sessions.removeAll { $0.id == id }
        persist()
    }

    func clearAll() {
        sessions = []
        persist()
    }
}
