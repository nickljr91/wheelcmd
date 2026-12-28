//
//  CommandPaletteView.swift
//  wheelcmd
//
//  The Ask AI bar. Uses a real NSVisualEffectView for Spotlight vibrancy and an
//  auto-focusing NSTextField so it's ready to type the moment it appears. When the
//  bar opens with a pre-filled prompt (type-to-ask from the wheel) the caret lands
//  at the end instead of select-all, so the user just keeps typing.
//

import SwiftUI
import AppKit

// MARK: - Spotlight vibrancy

/// A live blur that samples the desktop behind the window — the real Spotlight look.
struct VisualEffectBlur: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blending: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blending
        view.state = .active
        view.isEmphasized = true
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = blending
    }
}

// MARK: - Auto-focusing search field

/// An NSTextField that grabs first responder as soon as it's in a window (so the
/// palette is instantly ready to type, like Spotlight) and forwards Return/Esc.
struct SpotlightSearchField: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var onSubmit: () -> Void
    var onCancel: () -> Void

    func makeNSView(context: Context) -> NSTextField {
        let field = FocusOnAppearTextField()
        field.delegate = context.coordinator
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 26, weight: .regular)
        field.textColor = .labelColor
        field.placeholderString = placeholder
        field.lineBreakMode = .byTruncatingTail
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.allowsEditingTextAttributes = false
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        if field.stringValue != text { field.stringValue = text }
        field.placeholderString = placeholder
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        let parent: SpotlightSearchField
        init(_ parent: SpotlightSearchField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView,
                     doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)):
                parent.onSubmit(); return true
            case #selector(NSResponder.cancelOperation(_:)):
                parent.onCancel(); return true
            default:
                return false
            }
        }
    }
}

private final class FocusOnAppearTextField: NSTextField {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.window?.makeFirstResponder(self)
            // Becoming first responder selects all; with a pre-filled prompt we want
            // the caret at the end so the next keystroke appends rather than replaces.
            if !self.stringValue.isEmpty, let editor = self.currentEditor() {
                editor.selectedRange = NSRange(location: self.stringValue.count, length: 0)
            }
        }
    }
}

// MARK: - Palette

struct CommandPaletteView: View {
    @ObservedObject var model: CommandPaletteViewModel

    private var placeholder: String {
        model.editingAutomationID != nil ? "Describe the change…" : "Ask anything…"
    }

    var body: some View {
        VStack(spacing: 0) {
            card
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                SpotlightSearchField(
                    text: $model.query,
                    placeholder: placeholder,
                    onSubmit: { model.submit() },
                    onCancel: { model.controller?.dismiss() }
                )

                modeChip
            }
            .padding(.horizontal, 20)
            .frame(height: 60)
        }
        .background(VisualEffectBlur(material: .hudWindow))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.35), radius: 30, y: 14)
    }

    private var chipLabel: String {
        if model.editingAutomationID != nil { return "Editing" }
        return model.isMapsQuery ? "Maps" : "AI"
    }

    private var modeChip: some View {
        Text(chipLabel)
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.accentColor.opacity(0.22)))
            .foregroundStyle(Color.accentColor)
    }
}
