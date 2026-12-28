//
//  VariableResolver.swift
//  wheelcmd
//
//  Simple input resolver for dynamic script arguments
//

import Foundation
import AppKit
import Combine

// MARK: - Variable Resolver
class VariableResolver: ObservableObject {
    static let shared = VariableResolver()
    
    @Published var showInputOverlay: Bool = false
    @Published var inputText: String = ""
    
    weak var inputPanel: NSPanel?
    private var completionHandler: ((String?) -> Void)?
    
    private init() {}
    
    /// Show simple input dialog
    func showSimpleInput(completion: @escaping (String?) -> Void) {
        DispatchQueue.main.async { [weak self] in
            self?.inputText = ""
            self?.completionHandler = completion
            self?.showInputOverlay = true
            self?.inputPanel?.center()
            self?.inputPanel?.makeKeyAndOrderFront(nil)
        }
    }
    
    /// Submit the input value
    func submitInput(_ value: String) {
        guard let handler = completionHandler else { return }
        
        DispatchQueue.main.async { [weak self] in
            self?.showInputOverlay = false
            self?.completionHandler = nil
            self?.inputPanel?.orderOut(nil)
            handler(value)
        }
    }
    
    /// Cancel the input process
    func cancelInput() {
        guard let handler = completionHandler else { return }
        
        DispatchQueue.main.async { [weak self] in
            self?.showInputOverlay = false
            self?.completionHandler = nil
            self?.inputPanel?.orderOut(nil)
            // Return nil to indicate cancellation
            handler(nil)
        }
    }
}
