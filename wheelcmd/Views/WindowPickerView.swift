//
//  WindowPickerView.swift
//  wheelcmd
//
//  CleanShot-style window picker: hover to highlight the window under the cursor,
//  click to select it for recording. Rects are pre-converted to screen-local,
//  top-left coordinates by WindowPickerController.
//

import SwiftUI

struct PickableWindow: Identifiable {
    let id: CGWindowID
    let rect: CGRect   // screen-local, top-left origin
    let title: String
}

struct WindowPickerView: View {
    let windows: [PickableWindow]           // front-to-back order
    let onPick: (CGWindowID) -> Void
    let onCancel: () -> Void

    @State private var hovered: CGWindowID?

    private var hoveredWindow: PickableWindow? {
        windows.first { $0.id == hovered }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { ctx, size in
                var dim = Path(CGRect(origin: .zero, size: size))
                if let h = hoveredWindow { dim.addRect(h.rect) }
                ctx.fill(dim, with: .color(.black.opacity(0.4)), style: FillStyle(eoFill: true))
                if let h = hoveredWindow {
                    let border = Path(roundedRect: h.rect, cornerRadius: 6)
                    ctx.stroke(border, with: .color(.white), style: StrokeStyle(lineWidth: 3))
                    ctx.stroke(border, with: .color(.accentColor.opacity(0.6)), style: StrokeStyle(lineWidth: 6))
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover(coordinateSpace: .local) { phase in
                switch phase {
                case .active(let p): hovered = topWindow(at: p)?.id
                case .ended: hovered = nil
                }
            }
            .onTapGesture { if let hovered { onPick(hovered) } }

            // Title chip near the hovered window (or a hint when nothing is hovered).
            if let h = hoveredWindow {
                Text(h.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(.black.opacity(0.7)))
                    .position(x: h.rect.midX, y: max(h.rect.minY - 16, 20))
            } else {
                Text("Click a window to record  ·  Esc to cancel")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Capsule().fill(.black.opacity(0.6)))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }

            Button("", action: onCancel).keyboardShortcut(.cancelAction).opacity(0)
        }
        .ignoresSafeArea()
    }

    /// Topmost window (front-to-back order) whose rect contains the point.
    private func topWindow(at p: CGPoint) -> PickableWindow? {
        windows.first { $0.rect.contains(p) }
    }
}
