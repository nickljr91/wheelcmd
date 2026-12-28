//
//  InputPromptView.swift
//  wheelcmd
//
//  UI for dynamic argument input overlay
//

import SwiftUI

// MARK: - Input Prompt Overlay
struct InputPromptOverlay: View {
    @ObservedObject var resolver = VariableResolver.shared
    @State private var inputValue: String = ""
    @FocusState private var isInputFocused: Bool
    
    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("Script Arguments")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                
                Spacer()
                
                Button(action: {
                    resolver.cancelInput()
                }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.white.opacity(0.8))
                        .font(.system(size: 18))
                }
                .buttonStyle(.plain)
                .help("Cancel")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color(red: 0.2, green: 0.2, blue: 0.2))
            
            // Input area
            VStack(spacing: 12) {
                // Question
                Text("Enter arguments for the script (space-separated)")
                    .font(.system(size: 13))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                
                // Input field
                TextField("Arguments", text: $inputValue)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(red: 0.15, green: 0.15, blue: 0.15))
                    )
                    .foregroundColor(.white)
                    .focused($isInputFocused)
                    .onSubmit {
                        submitInput()
                    }
                
                // Action buttons
                HStack(spacing: 12) {
                    Spacer()
                    
                    Button(action: {
                        resolver.cancelInput()
                    }) {
                        Text("Cancel")
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.8))
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.escape, modifiers: [])
                    
                    Button(action: {
                        submitInput()
                    }) {
                        HStack(spacing: 4) {
                            Text("Run Script")
                            Image(systemName: "arrow.right.circle.fill")
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color.blue)
                        )
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.return, modifiers: [])
                }
            }
            .padding(16)
            .background(Color(red: 0.25, green: 0.25, blue: 0.25))
        }
        .frame(width: 500)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(red: 0.2, green: 0.2, blue: 0.2))
                .shadow(color: .black.opacity(0.5), radius: 20, x: 0, y: 10)
        )
        .onAppear {
            inputValue = ""
            // Force focus after a short delay to ensure the view is fully rendered
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                isInputFocused = true
            }
        }
    }
    
    private func submitInput() {
        resolver.submitInput(inputValue)
    }
}
