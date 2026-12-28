//
//  ScreenshotEditorView.swift
//  wheelcmd
//
//  A lightweight markup editor for a captured screenshot: pen/marker, highlighter,
//  filled or outlined shapes, quick blur (redaction), and an object eraser, with
//  undo/redo. Export flattens annotations onto the image at its native resolution.
//

import SwiftUI
import Combine
import CoreImage
import CoreImage.CIFilterBuiltins

// MARK: - Tools & annotation model

enum EditorTool: String, CaseIterable, Identifiable {
    case pen, highlight, rectangle, ellipse, arrow, blur, eraser
    var id: String { rawValue }

    var icon: String {
        switch self {
        case .pen: return "pencil.tip"
        case .highlight: return "highlighter"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .arrow: return "arrow.up.right"
        case .blur: return "drop.fill"
        case .eraser: return "eraser"
        }
    }

    var label: String {
        switch self {
        case .pen: return "Pen"
        case .highlight: return "Highlight"
        case .rectangle: return "Rectangle"
        case .ellipse: return "Ellipse"
        case .arrow: return "Arrow"
        case .blur: return "Blur"
        case .eraser: return "Eraser"
        }
    }

    var supportsFill: Bool { self == .rectangle || self == .ellipse }
}

struct Annotation: Identifiable, Equatable {
    enum Kind { case pen, highlight, rect, ellipse, arrow, blur }

    let id = UUID()
    var kind: Kind
    var points: [CGPoint]
    var color: Color
    var lineWidth: CGFloat
    var filled: Bool

    /// Bounding rect from the first/last drag points (for shapes & blur).
    var rect: CGRect {
        guard let a = points.first, let b = points.last else { return .zero }
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    }

    /// Whether an eraser touch at `point` should remove this annotation.
    func hitTest(point: CGPoint, radius: CGFloat) -> Bool {
        switch kind {
        case .pen, .highlight:
            return points.contains { hypot($0.x - point.x, $0.y - point.y) <= radius + lineWidth }
        case .rect, .ellipse, .arrow, .blur:
            return rect.insetBy(dx: -radius, dy: -radius).contains(point)
        }
    }
}

// MARK: - Editor model

@MainActor
final class ScreenshotEditorModel: ObservableObject {
    let image: NSImage
    let blurredImage: NSImage
    let displaySize: CGSize
    let pixelSize: CGSize

    @Published var tool: EditorTool = .pen
    @Published var color: Color = .red
    @Published var lineWidth: CGFloat = 4
    @Published var filled: Bool = false
    /// "Make it pop": rounded corners + drop shadow on a transparent, padded backdrop.
    @Published var polished: Bool = false
    @Published var annotations: [Annotation] = []
    @Published var current: Annotation?

    private var undoStack: [[Annotation]] = []
    private var redoStack: [[Annotation]] = []
    private var gestureSnapshot: [Annotation]?

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    init(image: NSImage) {
        self.image = image
        let px = ScreenshotPolish.pixelSize(of: image)
        self.pixelSize = px
        self.blurredImage = Self.makeBlurred(image)
        let maxCanvas = CGSize(width: 980, height: 580)
        let scale = min(maxCanvas.width / px.width, maxCanvas.height / px.height, 1)
        self.displaySize = CGSize(width: px.width * scale, height: px.height * scale)
    }

    // MARK: Drawing gesture

    func begin(at p: CGPoint) {
        gestureSnapshot = annotations
        switch tool {
        case .eraser:
            erase(at: p)
        case .pen:
            current = Annotation(kind: .pen, points: [p], color: color, lineWidth: lineWidth, filled: false)
        case .highlight:
            current = Annotation(kind: .highlight, points: [p], color: color, lineWidth: lineWidth, filled: false)
        case .rectangle:
            current = Annotation(kind: .rect, points: [p, p], color: color, lineWidth: lineWidth, filled: filled)
        case .ellipse:
            current = Annotation(kind: .ellipse, points: [p, p], color: color, lineWidth: lineWidth, filled: filled)
        case .arrow:
            current = Annotation(kind: .arrow, points: [p, p], color: color, lineWidth: lineWidth, filled: false)
        case .blur:
            current = Annotation(kind: .blur, points: [p, p], color: color, lineWidth: lineWidth, filled: true)
        }
    }

    func update(to p: CGPoint) {
        if tool == .eraser { erase(at: p); return }
        guard var c = current else { return }
        switch c.kind {
        case .pen, .highlight:
            c.points.append(p)
        case .rect, .ellipse, .arrow, .blur:
            c.points = [c.points.first ?? p, p]
        }
        current = c
    }

    func end() {
        if let c = current, isValid(c) {
            annotations.append(c)
        }
        current = nil
        if let snap = gestureSnapshot, snap != annotations {
            undoStack.append(snap)
            redoStack.removeAll()
        }
        gestureSnapshot = nil
    }

    private func isValid(_ c: Annotation) -> Bool {
        switch c.kind {
        case .pen, .highlight:
            return c.points.count > 1
        case .rect, .ellipse, .arrow, .blur:
            return c.rect.width > 3 || c.rect.height > 3
        }
    }

    private func erase(at p: CGPoint) {
        annotations.removeAll { $0.hitTest(point: p, radius: 12) }
    }

    // MARK: Undo / redo / clear

    func undo() {
        guard let last = undoStack.popLast() else { return }
        redoStack.append(annotations)
        annotations = last
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(annotations)
        annotations = next
    }

    func clearAll() {
        guard !annotations.isEmpty else { return }
        undoStack.append(annotations)
        redoStack.removeAll()
        annotations = []
    }

    // MARK: Export

    /// Flatten annotations onto the base image at native resolution. When `polished`
    /// is on, the same rounded-corner + shadow + padding treatment shown in the editor
    /// is baked in (on a transparent background, so the shadow reads on any backdrop).
    func flatten() -> NSImage? {
        let canvas = AnnotationCanvas(
            image: image,
            blurredImage: blurredImage,
            annotations: annotations,
            current: nil,
            size: displaySize
        )
        .modifier(PolishModifier(active: polished, displaySize: displaySize))

        let renderer = ImageRenderer(content: canvas)
        renderer.isOpaque = false
        renderer.scale = displaySize.width > 0 ? pixelSize.width / displaySize.width : 1
        return renderer.nsImage
    }

    // MARK: Helpers

    private static func makeBlurred(_ image: NSImage) -> NSImage {
        guard let tiff = image.tiffRepresentation, let ci = CIImage(data: tiff) else { return image }
        let filter = CIFilter.gaussianBlur()
        filter.inputImage = ci.clampedToExtent()
        filter.radius = 16
        guard let output = filter.outputImage?.cropped(to: ci.extent),
              let cg = CIContext().createCGImage(output, from: ci.extent) else { return image }
        return NSImage(cgImage: cg, size: image.size)
    }
}

// MARK: - Canvas (shared by the live editor and the flatten renderer)

struct AnnotationCanvas: View {
    let image: NSImage
    let blurredImage: NSImage
    let annotations: [Annotation]
    let current: Annotation?
    let size: CGSize

    var body: some View {
        Canvas { context, _ in
            let full = CGRect(origin: .zero, size: size)
            context.draw(Image(nsImage: image), in: full)
            for ann in annotations { draw(ann, in: &context, full: full) }
            if let current { draw(current, in: &context, full: full) }
        }
        .frame(width: size.width, height: size.height)
    }

    private func draw(_ ann: Annotation, in context: inout GraphicsContext, full: CGRect) {
        switch ann.kind {
        case .pen:
            context.stroke(strokePath(ann.points), with: .color(ann.color),
                           style: StrokeStyle(lineWidth: ann.lineWidth, lineCap: .round, lineJoin: .round))
        case .highlight:
            context.stroke(strokePath(ann.points), with: .color(ann.color.opacity(0.32)),
                           style: StrokeStyle(lineWidth: ann.lineWidth * 4, lineCap: .round, lineJoin: .round))
        case .rect:
            let path = Path(roundedRect: ann.rect, cornerRadius: 2)
            if ann.filled { context.fill(path, with: .color(ann.color)) }
            else { context.stroke(path, with: .color(ann.color), lineWidth: ann.lineWidth) }
        case .ellipse:
            let path = Path(ellipseIn: ann.rect)
            if ann.filled { context.fill(path, with: .color(ann.color)) }
            else { context.stroke(path, with: .color(ann.color), lineWidth: ann.lineWidth) }
        case .arrow:
            context.stroke(arrowPath(from: ann.points.first ?? .zero, to: ann.points.last ?? .zero,
                                     lineWidth: ann.lineWidth),
                           with: .color(ann.color),
                           style: StrokeStyle(lineWidth: ann.lineWidth, lineCap: .round, lineJoin: .round))
        case .blur:
            var clipped = context
            clipped.clip(to: Path(ann.rect))
            clipped.draw(Image(nsImage: blurredImage), in: full)
        }
    }

    private func strokePath(_ pts: [CGPoint]) -> Path {
        var path = Path()
        guard let first = pts.first else { return path }
        path.move(to: first)
        for p in pts.dropFirst() { path.addLine(to: p) }
        return path
    }

    /// A line from `start` to `end` with a V-shaped arrowhead at `end`.
    private func arrowPath(from start: CGPoint, to end: CGPoint, lineWidth: CGFloat) -> Path {
        var path = Path()
        path.move(to: start)
        path.addLine(to: end)

        let angle = atan2(end.y - start.y, end.x - start.x)
        let headLength = max(12, lineWidth * 3.5)
        let headSpread = CGFloat.pi / 7
        let left = CGPoint(x: end.x - headLength * cos(angle - headSpread),
                           y: end.y - headLength * sin(angle - headSpread))
        let right = CGPoint(x: end.x - headLength * cos(angle + headSpread),
                            y: end.y - headLength * sin(angle + headSpread))
        path.move(to: end); path.addLine(to: left)
        path.move(to: end); path.addLine(to: right)
        return path
    }
}

// MARK: - "Make it pop" treatment

/// Rounds the corners, adds a soft drop shadow, and pads with transparent margin.
/// Applied as an outer decoration so the wrapped canvas keeps its own coordinate
/// space — annotation drawing coordinates are unaffected by the padding.
struct PolishModifier: ViewModifier {
    let active: Bool
    let displaySize: CGSize

    func body(content: Content) -> some View {
        if active {
            let pad = max(displaySize.width, displaySize.height) * 0.05
            let radius = min(displaySize.width, displaySize.height) * 0.035
            content
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                .shadow(color: .black.opacity(0.35), radius: pad * 0.45, x: 0, y: pad * 0.22)
                .padding(pad)
        } else {
            content
        }
    }
}

/// Standalone helpers for the "pop" treatment so the slide-in preview can apply it
/// to a plain `NSImage` without spinning up the full editor.
@MainActor
enum ScreenshotPolish {
    static func pixelSize(of image: NSImage) -> CGSize {
        let bitmaps = image.representations.compactMap { $0 as? NSBitmapImageRep }
        if let rep = bitmaps.max(by: { $0.pixelsWide < $1.pixelsWide }) {
            return CGSize(width: rep.pixelsWide, height: rep.pixelsHigh)
        }
        return image.size
    }

    /// Returns a new image with rounded corners + drop shadow on a transparent,
    /// padded backdrop, rendered at the source image's native resolution.
    static func apply(to image: NSImage) -> NSImage {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image }
        let content = Image(nsImage: image)
            .resizable()
            .frame(width: size.width, height: size.height)
            .modifier(PolishModifier(active: true, displaySize: size))
        let renderer = ImageRenderer(content: content)
        renderer.isOpaque = false
        renderer.scale = pixelSize(of: image).width / size.width
        return renderer.nsImage ?? image
    }
}

// MARK: - Editor view

struct ScreenshotEditorView: View {
    @StateObject private var model: ScreenshotEditorModel
    let onSave: (NSImage) -> Void
    let onCopy: (NSImage) -> Void
    let onClose: () -> Void

    @State private var dragging = false
    @State private var copied = false

    private let palette: [Color] = [.red, .orange, .yellow, .green, .blue, .purple, .black, .white]

    init(image: NSImage,
         onSave: @escaping (NSImage) -> Void,
         onCopy: @escaping (NSImage) -> Void,
         onClose: @escaping () -> Void) {
        _model = StateObject(wrappedValue: ScreenshotEditorModel(image: image))
        self.onSave = onSave
        self.onCopy = onCopy
        self.onClose = onClose
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            canvasArea
            Divider()
            bottomBar
        }
        .frame(minWidth: 700, minHeight: 480)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: Toolbar

    private var toolbar: some View {
        HStack(spacing: 14) {
            HStack(spacing: 4) {
                ForEach(EditorTool.allCases) { tool in
                    toolButton(tool)
                }
            }

            Divider().frame(height: 22)

            HStack(spacing: 5) {
                ForEach(palette, id: \.self) { c in
                    colorSwatch(c)
                }
            }

            Divider().frame(height: 22)

            Picker("Width", selection: $model.lineWidth) {
                Text("S").tag(CGFloat(2))
                Text("M").tag(CGFloat(4))
                Text("L").tag(CGFloat(8))
            }
            .pickerStyle(.segmented)
            .frame(width: 110)
            .labelsHidden()
            .help("Line thickness")

            Toggle("Fill", isOn: $model.filled)
                .toggleStyle(.button)
                .disabled(!model.tool.supportsFill)
                .help("Fill shapes")

            Toggle(isOn: $model.polished) {
                Label("Pop", systemImage: "sparkles")
            }
            .toggleStyle(.button)
            .help("Rounded corners + drop shadow")

            Spacer()

            Button(action: model.undo) { Image(systemName: "arrow.uturn.backward") }
                .disabled(!model.canUndo)
                .keyboardShortcut("z", modifiers: .command)
                .help("Undo")
            Button(action: model.redo) { Image(systemName: "arrow.uturn.forward") }
                .disabled(!model.canRedo)
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .help("Redo")
            Button(action: model.clearAll) { Image(systemName: "trash") }
                .disabled(model.annotations.isEmpty)
                .help("Clear all markup")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func toolButton(_ tool: EditorTool) -> some View {
        Button {
            model.tool = tool
        } label: {
            Image(systemName: tool.icon)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 30, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(model.tool == tool ? Color.accentColor.opacity(0.25) : Color.clear)
                )
                .foregroundStyle(model.tool == tool ? Color.accentColor : Color.primary)
        }
        .buttonStyle(.plain)
        .help(tool.label)
    }

    private func colorSwatch(_ c: Color) -> some View {
        Button {
            model.color = c
        } label: {
            Circle()
                .fill(c)
                .frame(width: 18, height: 18)
                .overlay(
                    Circle().strokeBorder(
                        model.color == c ? Color.accentColor : Color.primary.opacity(0.2),
                        lineWidth: model.color == c ? 2.5 : 1
                    )
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: Canvas

    private var canvasArea: some View {
        ScrollView([.horizontal, .vertical]) {
            AnnotationCanvas(
                image: model.image,
                blurredImage: model.blurredImage,
                annotations: model.annotations,
                current: model.current,
                size: model.displaySize
            )
            .overlay(
                RoundedRectangle(cornerRadius: 2)
                    .strokeBorder(Color.primary.opacity(model.polished ? 0 : 0.08), lineWidth: 1)
            )
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        if !dragging {
                            dragging = true
                            model.begin(at: value.startLocation)
                        }
                        model.update(to: value.location)
                    }
                    .onEnded { _ in
                        model.end()
                        dragging = false
                    }
            )
            .modifier(PolishModifier(active: model.polished, displaySize: model.displaySize))
            .animation(.easeInOut(duration: 0.2), value: model.polished)
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(nsColor: .underPageBackgroundColor))
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        HStack {
            Button("Close", action: onClose)
                .keyboardShortcut(.cancelAction)

            Spacer()

            Button {
                if let flat = model.flatten() {
                    onCopy(flat)
                    withAnimation { copied = true }
                }
            } label: {
                Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
            }
            .keyboardShortcut("c", modifiers: .command)

            Button {
                if let flat = model.flatten() { onSave(flat) }
            } label: {
                Label("Save", systemImage: "square.and.arrow.down")
            }
            .keyboardShortcut("s", modifiers: .command)
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}
