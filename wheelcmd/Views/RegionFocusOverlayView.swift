//
//  RegionFocusOverlayView.swift
//  wheelcmd
//
//  Dims everything outside the chosen recording region and keeps a bright frame
//  around it — a focus aid shown during the countdown + recording. Click-through,
//  and excluded from the capture (our app is filtered out), so it never appears
//  in the recorded video.
//

import SwiftUI

struct RegionFocusOverlayView: View {
    let rect: CGRect

    var body: some View {
        Canvas { ctx, size in
            // Dim everything, then punch out the region (even-odd fill).
            var dim = Path(CGRect(origin: .zero, size: size))
            dim.addRect(rect)
            ctx.fill(dim, with: .color(.black.opacity(0.38)), style: FillStyle(eoFill: true))

            // Subtle frame around the region: a soft dark seam under a crisp white
            // hairline, so it reads on any background without shouting.
            let border = Path(rect)
            ctx.stroke(border, with: .color(.black.opacity(0.18)), style: StrokeStyle(lineWidth: 2))
            ctx.stroke(border, with: .color(.white.opacity(0.7)), style: StrokeStyle(lineWidth: 1))
        }
        .ignoresSafeArea()
    }
}
