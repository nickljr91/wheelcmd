//
//  Theme.swift
//  wheelcmd
//
//  Shared design tokens for a consistent, minimal, native macOS look.
//  Reference these instead of inlining literal radii / spacing / icon sizes.
//

import SwiftUI

enum Theme {
    /// Corner radii. The codebase previously used a spread of 6/8/10/12/16;
    /// collapse to two values for visual consistency.
    enum Radius {
        static let small: CGFloat = 6
        static let card: CGFloat = 10
    }

    /// Standard spacing steps.
    enum Spacing {
        static let tight: CGFloat = 8
        static let row: CGFloat = 12
        static let section: CGFloat = 20
    }

    /// Icon sizing. Replaces the oversized 48/64pt decorative headers.
    enum IconSize {
        static let inline: CGFloat = 16
        static let status: CGFloat = 28
    }
}

extension View {
    /// Card-style background used by the non-Form panels (e.g. the Configuration
    /// editor) so they match the grouped Form look.
    func cardBackground() -> some View {
        background(
            RoundedRectangle(cornerRadius: Theme.Radius.card)
                .fill(Color(NSColor.controlBackgroundColor))
        )
    }
}
