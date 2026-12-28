//
//  ExecutionLogManager.swift
//  wheelcmd
//
//  Manages script execution logs and history
//

import Foundation
import SwiftUI
import Combine

// MARK: - Execution Log Entry
struct ExecutionLogEntry: Identifiable, Equatable {
    let id = UUID()
    let scriptPath: String
    let arguments: [String]
    let startTime: Date
    var endTime: Date?
    var exitCode: Int32?
    var stdout: String = ""
    var stderr: String = ""
    var isRunning: Bool = true
    
    var duration: TimeInterval? {
        guard let end = endTime else { return nil }
        return end.timeIntervalSince(startTime)
    }
    
    var durationString: String {
        guard let duration = duration else { return "Running..." }
        return String(format: "%.2fs", duration)
    }
    
    var statusString: String {
        if isRunning {
            return "Running..."
        } else if let code = exitCode {
            return code == 0 ? "Success" : "Failed (exit \(code))"
        }
        return "Unknown"
    }
    
    var isSuccess: Bool {
        return exitCode == 0 && !isRunning
    }
    
    var scriptName: String {
        return (scriptPath as NSString).lastPathComponent
    }
    
    var lastOutputLine: String {
        let allOutput = stdout + stderr
        let lines = allOutput.split(separator: "\n")
        return lines.last.map(String.init) ?? "Running..."
    }
    
    // Custom equality based on ID only
    static func == (lhs: ExecutionLogEntry, rhs: ExecutionLogEntry) -> Bool {
        return lhs.id == rhs.id
    }
}

// MARK: - Execution Log Manager
class ExecutionLogManager: ObservableObject {
    static let shared = ExecutionLogManager()
    
    @Published var currentExecution: ExecutionLogEntry?
    @Published var executionHistory: [ExecutionLogEntry] = []
    @Published var showLogDetails: Bool = false
    @Published var selectedLog: ExecutionLogEntry?
    
    private let maxHistoryCount = 20
    weak var overlayPanel: NSPanel?
    
    private init() {}
    
    /// Start tracking a new script execution
    func startExecution(scriptPath: String, arguments: [String]) -> UUID {
        let entry = ExecutionLogEntry(
            scriptPath: scriptPath,
            arguments: arguments,
            startTime: Date()
        )
        
        DispatchQueue.main.async { [weak self] in
            self?.currentExecution = entry
            self?.overlayPanel?.orderFront(nil)
        }
        
        return entry.id
    }
    
    /// Update current execution with new output
    func updateOutput(id: UUID, stdout: String? = nil, stderr: String? = nil) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self,
                  var current = self.currentExecution,
                  current.id == id else {
                return
            }
            
            if let newStdout = stdout {
                current.stdout += newStdout
            }
            if let newStderr = stderr {
                current.stderr += newStderr
            }
            
            self.currentExecution = current
        }
    }
    
    /// Mark execution as completed
    func completeExecution(id: UUID, exitCode: Int32) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self,
                  var current = self.currentExecution,
                  current.id == id else {
                return
            }
            
            current.endTime = Date()
            current.exitCode = exitCode
            current.isRunning = false
            
            // Update the current execution to trigger UI refresh
            self.currentExecution = current
            
            // Add to history
            self.executionHistory.insert(current, at: 0)
            
            // Trim history to max count
            if self.executionHistory.count > self.maxHistoryCount {
                self.executionHistory.removeLast()
            }
            
            // Show toast notification with "View details" action
            let isSuccess = exitCode == 0
            let message = isSuccess 
                ? "Script finished (\(current.durationString))"
                : "Script failed (exit \(exitCode), \(current.durationString))"
            
            ToastManager.shared.show(
                message,
                type: isSuccess ? .success : .error,
                duration: 3.0,
                action: { [weak self] in
                    self?.showDetails(for: current)
                },
                actionLabel: "View details"
            )
        }
    }
    
    /// Show log details panel
    func showDetails(for log: ExecutionLogEntry?) {
        DispatchQueue.main.async { [weak self] in
            self?.selectedLog = log
            self?.showLogDetails = true
        }
    }
    
    /// Clear all execution history
    func clearHistory() {
        DispatchQueue.main.async { [weak self] in
            self?.executionHistory.removeAll()
        }
    }
    
    /// Manually dismiss the current execution overlay
    func dismissCurrentExecution() {
        DispatchQueue.main.async { [weak self] in
            self?.currentExecution = nil
            self?.overlayPanel?.orderOut(nil)
        }
    }
}
