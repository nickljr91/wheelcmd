//
//  ExecutionLogView.swift
//  wheelcmd
//
//  UI components for displaying script execution logs
//

import SwiftUI

// MARK: - Active Execution Overlay
struct ActiveExecutionOverlay: View {
    @ObservedObject var logManager = ExecutionLogManager.shared
    @State private var isExpanded = false
    @State private var rotation: Double = 0
    
    var body: some View {
        VStack {
            if let execution = logManager.currentExecution {
                let allOutput = execution.stdout + execution.stderr
                let outputLines = allOutput.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
                let latestLine = outputLines.last ?? "Running..."
                let isFailed = !execution.isRunning && execution.exitCode != 0
                let isSuccess = !execution.isRunning && execution.exitCode == 0
                let backgroundColor = isFailed ? Color.red.opacity(0.5) : (isSuccess ? Color.green.opacity(0.5) : Color.black.opacity(0.5))
                
                VStack(spacing: 0) {
                    // Main row - always visible
                    HStack(spacing: 8) {
                        // Status icon
                        if execution.isRunning {
                            Circle()
                                .trim(from: 0, to: 0.7)
                                .stroke(Color.white, lineWidth: 2)
                                .frame(width: 14, height: 14)
                                .rotationEffect(Angle(degrees: rotation))
                                .onAppear {
                                    withAnimation(.linear(duration: 1).repeatForever(autoreverses: false)) {
                                        rotation = 360
                                    }
                                }
                        } else if isFailed {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.white)
                                .font(.system(size: 16))
                        } else {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.green)
                                .font(.system(size: 16))
                        }
                        
                        // Latest line
                        Text(latestLine)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.white)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        
                        // Expand/collapse button
                        Button(action: {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                isExpanded.toggle()
                            }
                        }) {
                            Image(systemName: isExpanded ? "chevron.up.circle.fill" : "chevron.down.circle.fill")
                                .foregroundColor(.white.opacity(0.8))
                                .font(.system(size: 16))
                        }
                        .buttonStyle(.plain)
                        .help(isExpanded ? "Collapse" : "Expand full log")
                        
                        // Close button - only show when script is completed
                        if !execution.isRunning {
                            Button(action: {
                                ExecutionLogManager.shared.dismissCurrentExecution()
                            }) {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(.white.opacity(0.8))
                                    .font(.system(size: 16))
                            }
                            .buttonStyle(.plain)
                            .help("Close")
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    
                    // Expanded view with all logs
                    if isExpanded {
                        Divider()
                            .background(Color.white.opacity(0.3))
                        
                        ScrollView {
                            VStack(alignment: .leading, spacing: 2) {
                                ForEach(Array(outputLines.enumerated()), id: \.offset) { _, line in
                                    Text(line)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundColor(.white.opacity(0.9))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                        }
                        .frame(maxHeight: 200)
                    }
                }
                .frame(minWidth: 500, maxWidth: 700)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(backgroundColor)
                        .shadow(color: .black.opacity(0.3), radius: 8, x: 0, y: 4)
                )
                .transition(.move(edge: .top).combined(with: .opacity))
                .animation(.spring(response: 0.3, dampingFraction: 0.8), value: execution.id)
            }
            
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            // Show panel if there's already an execution when view appears
            if logManager.currentExecution != nil {
                ExecutionLogManager.shared.overlayPanel?.orderFront(nil)
            }
        }
        .onChange(of: logManager.currentExecution) { _, newValue in
            // Panel visibility is now controlled by ExecutionLogManager.startExecution()
            // No need to control it here - just let the panel auto-update its content
        }
    }
}

// MARK: - Execution Log Details View
struct ExecutionLogDetailsView: View {
    let log: ExecutionLogEntry
    @Environment(\.dismiss) var dismiss
    @State private var copiedToClipboard = false
    
    private var fullLog: String {
        var result = ""
        if !log.stdout.isEmpty {
            result += "=== STDOUT ===\n\(log.stdout)\n"
        }
        if !log.stderr.isEmpty {
            result += "=== STDERR ===\n\(log.stderr)\n"
        }
        if result.isEmpty {
            result = "(No output)"
        }
        return result
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Script Execution Log")
                        .font(.headline)
                    Text(log.scriptName)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
            
            Divider()
            
            // Metadata
            VStack(alignment: .leading, spacing: 8) {
                InfoRow(label: "Status", value: log.statusString, valueColor: log.isSuccess ? .green : .red)
                InfoRow(label: "Exit Code", value: log.exitCode.map(String.init) ?? "N/A")
                InfoRow(label: "Duration", value: log.durationString)
                InfoRow(label: "Started", value: formatDate(log.startTime))
                if let endTime = log.endTime {
                    InfoRow(label: "Finished", value: formatDate(endTime))
                }
                if !log.arguments.isEmpty {
                    InfoRow(label: "Arguments", value: log.arguments.joined(separator: " "))
                }
            }
            .padding()
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(NSColor.controlBackgroundColor))
            )
            
            // Log output
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Output")
                        .font(.subheadline.weight(.semibold))
                    
                    Spacer()
                    
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(fullLog, forType: .string)
                        copiedToClipboard = true
                        
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            copiedToClipboard = false
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: copiedToClipboard ? "checkmark" : "doc.on.doc")
                            Text(copiedToClipboard ? "Copied" : "Copy")
                        }
                        .font(.caption)
                    }
                }
                
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if !log.stdout.isEmpty {
                            Text("STDOUT")
                                .font(.caption.weight(.bold))
                                .foregroundColor(.blue)
                                .padding(.bottom, 4)
                            
                            Text(log.stdout)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.bottom, 8)
                        }
                        
                        if !log.stderr.isEmpty {
                            Text("STDERR")
                                .font(.caption.weight(.bold))
                                .foregroundColor(.red)
                                .padding(.bottom, 4)
                            
                            Text(log.stderr)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        
                        if log.stdout.isEmpty && log.stderr.isEmpty {
                            Text("(No output)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .italic()
                        }
                    }
                    .padding()
                }
                .frame(maxHeight: 300)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(NSColor.textBackgroundColor))
                )
            }
            
            // Action buttons
            HStack {
                Spacer()
                
                Button("Close") {
                    dismiss()
                }
                .keyboardShortcut(.escape, modifiers: [])
            }
        }
        .padding()
        .frame(width: 600, height: 500)
    }
    
    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .medium
        return formatter.string(from: date)
    }
}

// MARK: - Info Row
struct InfoRow: View {
    let label: String
    let value: String
    var valueColor: Color = .primary
    
    var body: some View {
        HStack {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundColor(.secondary)
                .frame(width: 80, alignment: .leading)
            
            Text(value)
                .font(.caption)
                .foregroundColor(valueColor)
                .textSelection(.enabled)
        }
    }
}
