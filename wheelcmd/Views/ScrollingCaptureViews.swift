//
//  ScrollingCaptureViews.swift
//  wheelcmd
//
//  The three overlays for scrolling capture: region framing, the click-through capture
//  border, and the floating Stop/Cancel control.
//

import SwiftUI

// MARK: - Region framing

/// Full-screen dimmed overlay. Drag to frame a region; then Start or redraw.
/// Coordinates are reported in the overlay's local space, which maps 1:1 to the display
/// (and therefore to the ScreenCaptureKit source rect).
struct RegionSelectionView: View {
    let onStart: (CGRect) -> Void
    let onCancel: () -> Void
    /// Customization so the same framing overlay serves scrolling capture and recording.
    var hint: String = "Drag to frame the scrolling area"
    var startLabel: String = "Start Capture"
    var startIcon: String = "play.fill"
    var startTint: Color = .accentColor
    /// When true, the control bar sits in the center of the framed region (and
    /// stays centered as it's resized) instead of below it. Used for recording.
    var centerControls: Bool = false

    @State private var rect: CGRect?
    @State private var dragMode: DragMode = .idle
    @State private var startRect: CGRect = .zero

    private enum Handle: Equatable { case tl, t, tr, r, br, b, bl, l }
    private enum DragMode: Equatable { case idle, drawing, moving, resizing(Handle) }

    private let handleHit: CGFloat = 22   // touch-target radius for edges/corners
    private let minSize: CGFloat = 24

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // Dimmed backdrop with the selection "cut out" + resize handles.
                Canvas { ctx, size in
                    var dim = Path(CGRect(origin: .zero, size: size))
                    if let r = rect { dim.addRect(r) }
                    ctx.fill(dim, with: .color(.black.opacity(0.38)), style: FillStyle(eoFill: true))
                    if let r = rect {
                        ctx.stroke(Path(r), with: .color(.white.opacity(0.95)),
                                   style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                        // Handles (drawn only; hit-testing happens in the gesture).
                        for p in handlePoints(r) {
                            let box = CGRect(x: p.x - 4.5, y: p.y - 4.5, width: 9, height: 9)
                            ctx.fill(Path(roundedRect: box, cornerRadius: 2), with: .color(.white))
                            ctx.stroke(Path(roundedRect: box, cornerRadius: 2),
                                       with: .color(.black.opacity(0.3)), lineWidth: 0.5)
                        }
                    }
                }
                .contentShape(Rectangle())
                .gesture(regionGesture(bounds: geo.size))

                // Hint before the first drag.
                if rect == nil {
                    Text(hint)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(Capsule().fill(.black.opacity(0.55)))
                }

                // Controls + size readout anchored to the selection.
                if let r = rect, r.width > 8, r.height > 8 {
                    controls(for: r)
                }

                // Esc cancels.
                Button("", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
            }
            .ignoresSafeArea()
        }
    }

    // MARK: - Draw / move / resize

    private func regionGesture(bounds: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .local)
            .onChanged { value in
                if dragMode == .idle {
                    startRect = rect ?? .zero
                    dragMode = detectMode(at: value.startLocation)
                }
                switch dragMode {
                case .drawing:
                    rect = rectBetween(value.startLocation, clampPoint(value.location, bounds))
                case .moving:
                    rect = clampMove(startRect, by: value.translation, bounds: bounds)
                case .resizing(let h):
                    rect = resize(startRect, handle: h, to: clampPoint(value.location, bounds))
                case .idle:
                    break
                }
            }
            .onEnded { _ in dragMode = .idle }
    }

    /// Decide what a drag starting at `p` should do, based on the existing rect.
    private func detectMode(at p: CGPoint) -> DragMode {
        guard let r = rect, r.width > 4, r.height > 4 else { return .drawing }
        let near = { (a: CGPoint, b: CGPoint) in hypot(a.x - b.x, a.y - b.y) <= handleHit }
        if near(p, CGPoint(x: r.minX, y: r.minY)) { return .resizing(.tl) }
        if near(p, CGPoint(x: r.maxX, y: r.minY)) { return .resizing(.tr) }
        if near(p, CGPoint(x: r.minX, y: r.maxY)) { return .resizing(.bl) }
        if near(p, CGPoint(x: r.maxX, y: r.maxY)) { return .resizing(.br) }
        let insideX = p.x > r.minX + handleHit && p.x < r.maxX - handleHit
        let insideY = p.y > r.minY + handleHit && p.y < r.maxY - handleHit
        if abs(p.y - r.minY) <= handleHit && insideX { return .resizing(.t) }
        if abs(p.y - r.maxY) <= handleHit && insideX { return .resizing(.b) }
        if abs(p.x - r.minX) <= handleHit && insideY { return .resizing(.l) }
        if abs(p.x - r.maxX) <= handleHit && insideY { return .resizing(.r) }
        if r.contains(p) { return .moving }
        return .drawing // dragging on empty space reframes from scratch
    }

    private func handlePoints(_ r: CGRect) -> [CGPoint] {
        [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
         CGPoint(x: r.maxX, y: r.midY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.midX, y: r.maxY),
         CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.midY)]
    }

    private func clampPoint(_ p: CGPoint, _ b: CGSize) -> CGPoint {
        CGPoint(x: min(max(p.x, 0), b.width), y: min(max(p.y, 0), b.height))
    }

    /// Move the whole rect by a translation, keeping it fully on-screen.
    private func clampMove(_ r0: CGRect, by t: CGSize, bounds b: CGSize) -> CGRect {
        let x = min(max(r0.minX + t.width, 0), max(0, b.width - r0.width))
        let y = min(max(r0.minY + t.height, 0), max(0, b.height - r0.height))
        return CGRect(x: x, y: y, width: r0.width, height: r0.height)
    }

    /// Resize by moving the edge(s) owned by `handle` to point `p`. Flipping past
    /// the opposite edge is handled by normalizing min/max.
    private func resize(_ r0: CGRect, handle h: Handle, to p: CGPoint) -> CGRect {
        var minX = r0.minX, minY = r0.minY, maxX = r0.maxX, maxY = r0.maxY
        switch h {
        case .tl: minX = p.x; minY = p.y
        case .t:  minY = p.y
        case .tr: maxX = p.x; minY = p.y
        case .r:  maxX = p.x
        case .br: maxX = p.x; maxY = p.y
        case .b:  maxY = p.y
        case .bl: minX = p.x; maxY = p.y
        case .l:  minX = p.x
        }
        return CGRect(x: min(minX, maxX), y: min(minY, maxY),
                      width: abs(maxX - minX), height: abs(maxY - minY))
    }

    @ViewBuilder
    private func controls(for r: CGRect) -> some View {
        VStack(spacing: 8) {
            Text("\(Int(r.width)) × \(Int(r.height))")
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.white)

            HStack(spacing: 8) {
                Button(action: { onStart(r) }) {
                    Label(startLabel, systemImage: startIcon)
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(startTint))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.return, modifiers: [])

                Button(action: { rect = nil }) {
                    Text("Redo")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(.white.opacity(0.18)))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                Button(action: onCancel) {
                    Text("Cancel")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(.white.opacity(0.18)))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
        }
        // Recording: centered inside the region and tracks its center through
        // resizing. Scrolling capture: anchored just below the region.
        .position(x: r.midX, y: centerControls ? r.midY : r.maxY + 70)
    }

    private func rectBetween(_ a: CGPoint, _ b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    }
}

// MARK: - Capture border (click-through)

/// Just an animated border around the region, drawn over the live content.
struct CaptureBorderView: View {
    let rect: CGRect
    @State private var pulse = false

    var body: some View {
        Canvas { ctx, _ in
            ctx.stroke(
                Path(rect),
                with: .color(Color.accentColor.opacity(pulse ? 0.5 : 1.0)),
                style: StrokeStyle(lineWidth: 3)
            )
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }
}

// MARK: - Capture control (Stop / Cancel)

struct CaptureControlView: View {
    @ObservedObject var progress: ScrollCaptureProgress
    let onStop: () -> Void
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onStop) {
                HStack(spacing: 6) {
                    Image(systemName: "stop.fill")
                    Text("Stop")
                }
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 16).padding(.vertical, 9)
                .background(Capsule().fill(Color.red))
                .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.return, modifiers: [])

            VStack(alignment: .leading, spacing: 1) {
                Text("Scroll the content…")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary)
                Text("\(progress.height) px captured")
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            Button(action: onCancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(.primary.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .help("Cancel (Esc)")
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.white.opacity(0.12), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.3), radius: 16, y: 6)
        .padding(2)
    }
}
