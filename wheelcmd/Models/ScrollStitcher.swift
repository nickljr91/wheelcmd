//
//  ScrollStitcher.swift
//  wheelcmd
//
//  Stitches a sequence of fixed-region screenshots taken while the user scrolls into one
//  tall image.
//
//  Key ideas:
//  • Signed offset matching — between frames it finds a vertical shift (positive = scrolled
//    down, negative = up) by matching per-row grayscale signatures, so up/down/mixed
//    scrolling all work.
//  • Sticky bands — pinned chrome (e.g. a sticky nav header or footer) stays put while the
//    body scrolls. Those bands are detected once, excluded from the scrolling content, and
//    composited exactly once (header at top, footer at bottom) so they don't repeat.
//  • No blind extrapolation — if two frames don't overlap (a fast flick), that transition is
//    skipped rather than guessed, which avoids duplicating whole frames.
//

import CoreGraphics
import Foundation

final class ScrollStitcher {
    private let sampleColumns = 24
    private let matchTolerance: Double = 14
    private let minMatchRatio: Double = 0.80
    private let minOverlapRows = 16
    private let minScrollDelta = 2
    /// Sticky bands can't exceed this fraction of the frame (guards against false positives
    /// on near-uniform or repetitive content).
    private let maxStickyFraction = 0.45

    private var width = 0
    private var frameHeight = 0

    // Pre-scroll reference (used until the first real scroll reveals the sticky layout).
    private var refFrame: CGImage?
    private var refSig: [[UInt8]]?
    private var started = false

    // Sticky layout (in frame-row coordinates).
    private var stickyTop = 0
    private var stickyBottom = 0
    private var headerImage: CGImage?
    private var footerImage: CGImage?
    private var contentHeight = 0

    // Stitched content, positioned in absolute content-scroll coordinates.
    private var segments: [(top: Int, image: CGImage)] = []
    private var coveredTop = 0
    private var coveredBottom = 0
    private var position = 0
    private var lastContentSig: [[UInt8]]?

    private(set) var frameCount = 0
    private(set) var didGrow = false

    var capturedHeight: Int {
        started ? stickyTop + stickyBottom + max(0, coveredBottom - coveredTop)
                : (refFrame?.height ?? 0)
    }

    // MARK: - Ingest

    @discardableResult
    func add(frame: CGImage) -> Int {
        guard let sig = Self.signatures(of: frame, columns: sampleColumns) else { return 0 }
        frameCount += 1

        // Establish / slide the pre-scroll reference.
        if refFrame == nil || frame.width != width || frame.height != frameHeight {
            width = frame.width
            frameHeight = frame.height
            refFrame = frame
            refSig = sig
            started = false
            return 0
        }

        if !started {
            // Wait for the first real scroll, then lock in the sticky layout.
            guard let offset = bestSignedOffset(refSig!, sig), abs(offset) >= minScrollDelta else {
                // No movement yet — keep the latest clean frame as the reference.
                refFrame = frame
                refSig = sig
                return 0
            }
            lockStickyLayout(referenceFrame: refFrame!, refSig: refSig!, currentSig: sig)
            started = true

            // Integrate this first scrolled frame using a content-band offset.
            let contentOffset = bestSignedOffset(slice(refSig!), slice(sig)) ?? offset
            lastContentSig = slice(sig)
            position += contentOffset
            integrate(frame: frame, offset: contentOffset)
            return contentOffset
        }

        // Steady state: match on the content band only (header/footer noise removed).
        let curContent = slice(sig)
        defer { lastContentSig = curContent }
        guard let offset = bestSignedOffset(lastContentSig!, curContent) else { return 0 } // no overlap → skip
        guard abs(offset) >= minScrollDelta else { return 0 }

        position += offset
        integrate(frame: frame, offset: offset)
        return offset
    }

    /// Determine pinned top/bottom bands and seed the content composite from the reference.
    private func lockStickyLayout(referenceFrame: CGImage, refSig: [[UInt8]], currentSig: [[UInt8]]) {
        let h = refSig.count
        let cap = Int(Double(h) * maxStickyFraction)

        var top = 0
        while top < h && rowsMatch(currentSig[top], refSig[top]) { top += 1 }
        var bot = 0
        while bot < h && rowsMatch(currentSig[h - 1 - bot], refSig[h - 1 - bot]) { bot += 1 }

        stickyTop = min(top, cap)
        stickyBottom = min(bot, cap)
        contentHeight = frameHeight - stickyTop - stickyBottom

        if stickyTop > 0 { headerImage = cropRows(referenceFrame, from: 0, to: stickyTop) }
        if stickyBottom > 0 { footerImage = cropRows(referenceFrame, from: frameHeight - stickyBottom, to: frameHeight) }

        // Seed with the reference frame's content band at content position 0.
        if let seed = cropRows(referenceFrame, from: stickyTop, to: frameHeight - stickyBottom) {
            segments = [(0, seed)]
            coveredTop = 0
            coveredBottom = contentHeight
            position = 0
        }
    }

    /// Copy rows of `frame`'s content band that fall outside the covered range.
    private func integrate(frame: CGImage, offset: Int) {
        let frameTop = position                       // content-coord top of this frame's content band
        let frameBottom = position + contentHeight

        // Reveal below.
        if frameBottom > coveredBottom {
            let revealWithin = max(0, coveredBottom - frameTop)   // rows into the content band
            let srcStart = stickyTop + revealWithin
            let srcEnd = frameHeight - stickyBottom
            if srcStart < srcEnd, let strip = cropRows(frame, from: srcStart, to: srcEnd) {
                segments.append((frameTop + revealWithin, strip))
                coveredBottom = frameBottom
                didGrow = true
            }
        }

        // Reveal above.
        if frameTop < coveredTop {
            let revealWithin = min(contentHeight, coveredTop - frameTop)
            let srcStart = stickyTop
            let srcEnd = stickyTop + revealWithin
            if srcEnd > srcStart, let strip = cropRows(frame, from: srcStart, to: srcEnd) {
                segments.append((frameTop, strip))
                coveredTop = frameTop
                didGrow = true
            }
        }
    }

    // MARK: - Compose

    func finalize() -> CGImage? {
        // Never scrolled (or a single frame): just hand back the original capture.
        guard started, width > 0 else { return refFrame }

        let content = max(0, coveredBottom - coveredTop)
        let totalHeight = stickyTop + content + stickyBottom
        guard totalHeight > 0 else { return refFrame }

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil, width: width, height: totalHeight,
            bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        func draw(_ image: CGImage, fromTop: Int, height: Int) {
            let originY = totalHeight - fromTop - height
            ctx.draw(image, in: CGRect(x: 0, y: originY, width: width, height: height))
        }

        if let header = headerImage { draw(header, fromTop: 0, height: stickyTop) }
        for seg in segments {
            draw(seg.image, fromTop: stickyTop + (seg.top - coveredTop), height: seg.image.height)
        }
        if let footer = footerImage { draw(footer, fromTop: stickyTop + content, height: stickyBottom) }

        return ctx.makeImage()
    }

    // MARK: - Matching

    /// Signed offset `o` (positive = down) best aligning current onto previous:
    /// current[y] ≈ previous[y + o]. Returns nil when no offset has acceptable overlap.
    private func bestSignedOffset(_ previous: [[UInt8]], _ current: [[UInt8]]) -> Int? {
        let h = min(previous.count, current.count)
        guard h > 0 else { return nil }
        let maxOffset = h - 1

        func evaluate(_ o: Int) -> Double {
            let yStart = max(0, -o)
            let yEnd = min(h, h - o)
            let overlap = yEnd - yStart
            guard overlap >= minOverlapRows else { return .greatestFiniteMagnitude }
            var matched = 0, compared = 0
            var diffSum = 0.0
            var y = yStart
            while y < yEnd {
                let a = current[y], b = previous[y + o]
                var rowDiff = 0
                for c in 0..<a.count { rowDiff += abs(Int(a[c]) - Int(b[c])) }
                let mean = Double(rowDiff) / Double(a.count)
                if mean <= matchTolerance { matched += 1 }
                diffSum += mean
                compared += 1
                y += 2
            }
            guard compared > 0 else { return .greatestFiniteMagnitude }
            guard Double(matched) / Double(compared) >= minMatchRatio else { return .greatestFiniteMagnitude }
            return diffSum / Double(compared) + Double(abs(o)) * 0.01
        }

        var bestOffset = 0
        var bestScore = evaluate(0)
        var o = -maxOffset
        while o <= maxOffset {
            if o != 0 {
                let score = evaluate(o)
                if score < bestScore { bestScore = score; bestOffset = o }
            }
            o += 4
        }
        let lo = max(-maxOffset, bestOffset - 3), hi = min(maxOffset, bestOffset + 3)
        var r = lo
        while r <= hi {
            let score = evaluate(r)
            if score < bestScore { bestScore = score; bestOffset = r }
            r += 1
        }
        return bestScore == .greatestFiniteMagnitude ? nil : bestOffset
    }

    private func rowsMatch(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        var diff = 0
        for c in 0..<a.count { diff += abs(Int(a[c]) - Int(b[c])) }
        return Double(diff) / Double(a.count) <= matchTolerance
    }

    /// The content-band rows of a full-frame signature (header/footer removed).
    private func slice(_ sig: [[UInt8]]) -> [[UInt8]] {
        let end = sig.count - stickyBottom
        guard stickyTop < end else { return sig }
        return Array(sig[stickyTop..<end])
    }

    // MARK: - Pixel helpers

    private func cropRows(_ image: CGImage, from: Int, to: Int) -> CGImage? {
        guard to > from else { return nil }
        return image.cropping(to: CGRect(x: 0, y: from, width: width, height: to - from))
    }

    /// Per-row grayscale signatures, sampled across `columns`. Row 0 == visual top.
    private static func signatures(of image: CGImage, columns: Int) -> [[UInt8]]? {
        let w = image.width, h = image.height
        guard w > 0, h > 0 else { return nil }
        let bytesPerRow = w * 4
        var buffer = [UInt8](repeating: 0, count: bytesPerRow * h)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = buffer.withUnsafeMutableBytes({ raw -> CGContext? in
            CGContext(data: raw.baseAddress, width: w, height: h,
                      bitsPerComponent: 8, bytesPerRow: bytesPerRow, space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        }) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))

        let cols = (0..<columns).map { i in min(w - 1, (w * i) / columns + w / (columns * 2)) }
        var result = [[UInt8]](repeating: [UInt8](repeating: 0, count: columns), count: h)
        for row in 0..<h {
            let base = row * bytesPerRow
            var sig = [UInt8](repeating: 0, count: columns)
            for (i, x) in cols.enumerated() {
                let p = base + x * 4
                let r = Int(buffer[p]), g = Int(buffer[p + 1]), b = Int(buffer[p + 2])
                sig[i] = UInt8((r * 299 + g * 587 + b * 114) / 1000)
            }
            result[row] = sig
        }
        return result
    }
}
