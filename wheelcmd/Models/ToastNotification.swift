//
//  ToastNotification.swift
//  wheelcmd
//
//  Toast notification system for user feedback
//

import SwiftUI
import Combine

// MARK: - Toast Message Model
struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    let message: String
    let type: ToastType
    let duration: TimeInterval
    let action: (() -> Void)?
    let actionLabel: String?
    
    init(message: String, type: ToastType = .success, duration: TimeInterval = 2.0, action: (() -> Void)? = nil, actionLabel: String? = nil) {
        self.message = message
        self.type = type
        self.duration = duration
        self.action = action
        self.actionLabel = actionLabel
    }
    
    static func == (lhs: ToastMessage, rhs: ToastMessage) -> Bool {
        lhs.id == rhs.id
    }
    
    enum ToastType {
        case success
        case error
        case info
        
        var icon: String {
            switch self {
            case .success: return "checkmark.circle.fill"
            case .error: return "xmark.circle.fill"
            case .info: return "info.circle.fill"
            }
        }
        
        var color: Color {
            switch self {
            case .success: return .green
            case .error: return .red
            case .info: return .blue
            }
        }
    }
}

// MARK: - Toast Manager
class ToastManager: ObservableObject {
    static let shared = ToastManager()
    
    @Published var currentToast: ToastMessage?
    
    private init() {}
    
    func show(_ message: String, type: ToastMessage.ToastType = .success, duration: TimeInterval = 2.0, action: (() -> Void)? = nil, actionLabel: String? = nil) {
        let toast = ToastMessage(message: message, type: type, duration: duration, action: action, actionLabel: actionLabel)
        
        DispatchQueue.main.async { [weak self] in
            self?.currentToast = toast
            
            // Auto-dismiss after duration
            DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
                if self?.currentToast?.id == toast.id {
                    self?.currentToast = nil
                }
            }
        }
    }
    
    func dismiss() {
        currentToast = nil
    }
}

// MARK: - Toast View Modifier
struct ToastModifier: ViewModifier {
    @ObservedObject var toastManager = ToastManager.shared
    
    func body(content: Content) -> some View {
        ZStack {
            content
            
            if let toast = toastManager.currentToast {
                VStack {
                    Spacer()
                    
                    HStack(spacing: 12) {
                        Image(systemName: toast.type.icon)
                            .font(.system(size: 20))
                            .foregroundColor(toast.type.color)
                        
                        Text(toast.message)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.primary)
                        
                        if let action = toast.action, let label = toast.actionLabel {
                            Button(action: {
                                action()
                                toastManager.dismiss()
                            }) {
                                Text(label)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(.blue)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color(NSColor.windowBackgroundColor))
                            .shadow(color: .black.opacity(0.2), radius: 10, x: 0, y: 5)
                    )
                    .padding(.bottom, 20)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .animation(.spring(response: 0.4, dampingFraction: 0.8), value: toastManager.currentToast)
            }
        }
    }
}

extension View {
    func withToast() -> some View {
        modifier(ToastModifier())
    }
}
