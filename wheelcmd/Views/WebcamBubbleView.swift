//
//  WebcamBubbleView.swift
//  wheelcmd
//
//  The draggable webcam bubble: a live camera preview masked to a circle or
//  rounded square, with a manual zoom. This is the on-screen preview the user
//  positions; the same geometry is composited into the recording.
//

import SwiftUI
import AVFoundation

// MARK: - Draggable panel

final class WebcamBubblePanel: NSPanel {
    init(diameter: CGFloat, session: AVCaptureSession, controller: WebcamController) {
        let full = diameter + WebcamController.bubblePadding * 2
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: full, height: full),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.level = .statusBar
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false // the SwiftUI bubble draws its own layered shadow
        self.isMovableByWindowBackground = true
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isReleasedWhenClosed = false

        let host = NSHostingView(rootView: WebcamBubbleView())
        host.frame = contentRect(forFrameRect: frame)
        host.autoresizingMask = [.width, .height]
        self.contentView = host
    }

    override var canBecomeKey: Bool { false }
}

// MARK: - SwiftUI bubble

struct WebcamBubbleView: View {
    @ObservedObject var controller = WebcamController.shared

    var body: some View {
        ZStack {
            // Shadow source: a shape (same as the bubble) sitting behind the camera.
            // SwiftUI shadows on a real Shape are reliable (unlike shadowing a hosted
            // NSView), and it's fully covered by the camera so only its shadow shows.
            bubbleShape
                .fill(Color.black)
                .frame(width: controller.diameter, height: controller.diameter)
                .shadow(color: .black.opacity(0.45), radius: 18, y: 9)
                .shadow(color: .black.opacity(0.20), radius: 3, y: 1)

            // The camera view rounds itself (in the NSView) from the fixed diameter,
            // so changing the field of view / zoom never disturbs the shape.
            WebcamPreview(
                session: controller.session,
                zoom: controller.zoom,
                cornerRadius: cornerRadius
            )
            .frame(width: controller.diameter, height: controller.diameter)
        }
        .frame(width: controller.diameter + WebcamController.bubblePadding * 2,
               height: controller.diameter + WebcamController.bubblePadding * 2)
    }

    private var cornerRadius: CGFloat {
        controller.shape == .circle ? controller.diameter / 2 : controller.diameter * 0.22
    }

    private var bubbleShape: AnyInsettableShape {
        controller.shape == .circle
            ? AnyInsettableShape(Circle())
            : AnyInsettableShape(RoundedRectangle(cornerRadius: controller.diameter * 0.22, style: .continuous))
    }
}

/// Type-erased InsettableShape so the overlay can switch between circle / rounded rect.
struct AnyInsettableShape: InsettableShape {
    private let pathMaker: (CGRect) -> Path
    private let insetMaker: (CGFloat) -> AnyInsettableShape

    init<S: InsettableShape>(_ shape: S) {
        pathMaker = { shape.path(in: $0) }
        insetMaker = { AnyInsettableShape(shape.inset(by: $0)) }
    }
    func path(in rect: CGRect) -> Path { pathMaker(rect) }
    func inset(by amount: CGFloat) -> AnyInsettableShape { insetMaker(amount) }
}

// MARK: - AVCaptureVideoPreviewLayer wrapper

struct WebcamPreview: NSViewRepresentable {
    let session: AVCaptureSession
    let zoom: CGFloat
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> WebcamPreviewNSView {
        let v = WebcamPreviewNSView()
        v.attach(session: session)
        return v
    }

    func updateNSView(_ nsView: WebcamPreviewNSView, context: Context) {
        nsView.apply(zoom: zoom, cornerRadius: cornerRadius)
    }
}

final class WebcamPreviewNSView: NSView {
    private let previewLayer = AVCaptureVideoPreviewLayer()
    private var zoom: CGFloat = 1.5
    private var cornerRadius: CGFloat = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer = CALayer()
        layer?.masksToBounds = true
        previewLayer.videoGravity = .resizeAspectFill
        layer?.addSublayer(previewLayer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func attach(session: AVCaptureSession) {
        previewLayer.session = session
    }

    // Rounding is driven by the fixed diameter (via cornerRadius), applied immediately —
    // not recomputed from bounds during a zoom relayout — so the shape is stable.
    func apply(zoom: CGFloat, cornerRadius: CGFloat) {
        self.zoom = zoom
        self.cornerRadius = cornerRadius
        layer?.cornerRadius = cornerRadius
        needsLayout = true
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.cornerRadius = cornerRadius
        // Zoom by sizing the preview layer larger than the bounds and centering it
        // (with resizeAspectFill + masksToBounds). Avoids the frame-vs-affineTransform
        // conflict that collapsed the layer when switching between zoom levels.
        let w = bounds.width * zoom
        let h = bounds.height * zoom
        previewLayer.frame = CGRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h)
        CATransaction.commit()
    }
}
