//
//  WebcamCompositor.swift
//  wheelcmd
//
//  Bakes the webcam bubble onto each screen frame for full-screen recordings.
//  Crops/zooms the camera to a centered square, masks it to a circle / rounded
//  square, and composites it at the bubble's on-screen position. Runs on the
//  screen-capture queue, so it holds no main-actor state.
//

import CoreImage
import CoreVideo
import AppKit

final class WebcamCompositor {
    private let ciContext = CIContext(options: [.cacheIntermediates: false])
    private var pool: CVPixelBufferPool?

    private let width: Int          // screen pixel width
    private let height: Int         // screen pixel height
    private let scale: CGFloat      // points -> pixels
    private let screenFrame: CGRect // recording screen frame, global AppKit points

    private var cachedMask: CIImage?
    private var cachedMaskKey: String = ""

    init(width: Int, height: Int, scale: CGFloat, screenFrame: CGRect) {
        self.width = width
        self.height = height
        self.scale = scale
        self.screenFrame = screenFrame
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]
        ]
        CVPixelBufferPoolCreate(nil, nil, attrs as CFDictionary, &pool)
    }

    /// Composite the webcam bubble over `screen`. Returns nil if there's no webcam
    /// frame yet (caller should fall back to appending the screen frame as-is).
    func composite(screen: CVPixelBuffer, snapshot: WebcamFrameStore.Snapshot) -> CVPixelBuffer? {
        guard let webcam = snapshot.buffer, let pool else { return nil }

        let screenCI = CIImage(cvPixelBuffer: screen)

        // Zoom crop: centered square of the camera, tightened by `zoom`.
        let wW = CGFloat(CVPixelBufferGetWidth(webcam))
        let wH = CGFloat(CVPixelBufferGetHeight(webcam))
        let side = min(wW, wH) / max(snapshot.zoom, 0.1)
        let crop = CGRect(x: (wW - side) / 2, y: (wH - side) / 2, width: side, height: side)
        var cam = CIImage(cvPixelBuffer: webcam)
            .cropped(to: crop)
            .transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))

        // Scale the square to the bubble's pixel diameter.
        let d = max(2, snapshot.diameter * scale)
        let s = d / side
        cam = cam.transformed(by: CGAffineTransform(scaleX: s, y: s))

        // Mask to circle / rounded square (alpha), keeping webcam only inside the shape.
        let mask = maskImage(diameter: d, circle: snapshot.circle)
        let masked = cam.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputMaskImageKey: mask,
            kCIInputBackgroundImageKey: CIImage.empty()
        ])

        // Position: bubble center (global points) -> screen-local pixels -> CI (y-up).
        let localCenterX = snapshot.centerGlobal.x - screenFrame.minX
        let localCenterYTop = screenFrame.maxY - snapshot.centerGlobal.y
        let originXPix = localCenterX * scale - d / 2
        let originYTopPix = localCenterYTop * scale - d / 2
        let ciY = CGFloat(height) - (originYTopPix + d)

        // Soft drop shadow so the bubble looks layered in the recording too (no outline).
        let shadow = mask
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0.5)
            ])
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: max(2, d * 0.05)])
        let dropOffset = d * 0.04
        let shadowPlaced = shadow.transformed(by: CGAffineTransform(translationX: originXPix.rounded(), y: (ciY - dropOffset).rounded()))
        let webcamPlaced = masked.transformed(by: CGAffineTransform(translationX: originXPix.rounded(), y: ciY.rounded()))

        let composed = webcamPlaced.composited(over: shadowPlaced.composited(over: screenCI))

        var out: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out)
        guard let outBuffer = out else { return nil }
        ciContext.render(composed, to: outBuffer)
        return outBuffer
    }

    private func maskImage(diameter d: CGFloat, circle: Bool) -> CIImage {
        let key = "\(Int(d))-\(circle)"
        if key == cachedMaskKey, let cachedMask { return cachedMask }
        let size = max(2, Int(d.rounded()))
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                            bytesPerRow: 0, space: cs,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        let rect = CGRect(x: 0, y: 0, width: size, height: size)
        ctx?.clear(rect)
        ctx?.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        if circle {
            ctx?.fillEllipse(in: rect)
        } else {
            let r = CGFloat(size) * 0.22
            let path = CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
            ctx?.addPath(path)
            ctx?.fillPath()
        }
        let image = ctx?.makeImage().map { CIImage(cgImage: $0) } ?? CIImage.empty()
        cachedMask = image
        cachedMaskKey = key
        return image
    }
}
