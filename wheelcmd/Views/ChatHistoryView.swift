//
//  ChatHistoryView.swift
//  wheelcmd
//
//  Read-only transcript of a saved AI chat session (shown as a sheet from Settings).
//

import SwiftUI

struct ChatTranscriptView: View {
    let session: ChatSession
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var history = ChatHistoryStore.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles").foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text(session.title)
                        .font(.headline)
                        .lineLimit(1)
                    Text("\(session.provider) · \(session.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding()

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(session.messages) { message in
                        switch message.role {
                        case .user:
                            HStack {
                                Spacer(minLength: 40)
                                Text(message.text)
                                    .font(.system(size: 14))
                                    .textSelection(.enabled)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(Color.accentColor.opacity(0.20))
                                    )
                            }
                        case .assistant:
                            MarkdownText(text: message.text)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(16)
            }

            Divider()

            HStack {
                Button("Delete", role: .destructive) {
                    history.delete(session.id)
                    dismiss()
                }
                Spacer()
            }
            .padding(.horizontal)
            .padding(.vertical, 10)
        }
        .frame(width: 540, height: 520)
    }
}
