//
//  FeatureFlags.swift
//  wheelcmd
//
//  Compile-time switches for features that are built but hidden from users.
//

import Foundation

enum FeatureFlags {
    /// The built-in screenshot + screen-recording stack.
    ///
    /// **Off** while wheelcmd focuses on shortcuts + Ask AI. With this `false` the
    /// built-in capture code stays in the tree but is unreachable:
    /// - the wheel's Screenshot / Record quick-action buttons always hand off to an
    ///   external app (`CaptureProvider`, macOS Screenshot by default) — a stored
    ///   `.builtIn` provider is resolved to an external one at load,
    /// - the Settings → Capture tab shows only the external-app section (no built-in
    ///   toggle, no save-folder sections),
    /// - the menu-bar "Recent Screenshots…" / "Recent Recordings…" entries and the
    ///   recording indicator / ⇧⌘2 stop hotkey are gone,
    /// - "Capture Screenshot" is removed from the item-action pickers in the menu
    ///   editors (existing items keep their config but execute as a no-op with an
    ///   explanatory error).
    ///
    /// Flip to `true` to bring everything back; no other change is needed.
    static let captureEnabled = false
}
