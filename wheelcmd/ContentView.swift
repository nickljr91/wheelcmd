//
//  ContentView.swift
//  wheelcmd
//
//  Created by Long nguyen on 4/1/26.
//

import SwiftUI

// MARK: - Sub Menu Item
struct SubMenuItem: Identifiable {
    let id = UUID()
    let icon: String
    let label: String
    let action: () -> Void
    
    init(icon: String, label: String, action: @escaping () -> Void) {
        self.icon = icon
        self.label = label
        self.action = action
    }
}

// MARK: - Radial Menu Item
struct RadialMenuItem: Identifiable {
    let id = UUID()
    let icon: String
    let label: String
    let subItems: [SubMenuItem]
    let action: () -> Void
    
    init(icon: String, label: String, subItems: [SubMenuItem] = [], action: @escaping () -> Void) {
        self.icon = icon
        self.label = label
        self.subItems = subItems
        self.action = action
    }
}

// MARK: - Radial Menu View
struct RadialMenuView: View {
    let items: [RadialMenuItem]
    @Binding var isVisible: Bool
    @State private var hoveredItemId: UUID? = nil
    @State private var hoveredSubItemId: UUID? = nil
    @State private var hoverWorkItem: DispatchWorkItem? = nil
    @State private var isHoveringSubmenu: Bool = false
    
    // Configuration constants
    private let outerRadius: CGFloat = 160
    private let innerRadius: CGFloat = 50
    private let subMenuRadius: CGFloat = 220
    private let iconSize: CGFloat = 28
    private let subItemSize: CGFloat = 44  // Increased from 36 to 44
    private let subMenuItemSpacing: CGFloat = .pi / 8 // 22.5 degrees spacing between sub-items
    private let subItemHoverScale: CGFloat = 1.15
    private let viewPadding: CGFloat = 140
    private let hoverDelaySeconds: TimeInterval = 0.3
    
    // Color constants - more transparent and blacker
    private let wheelColor = Color(red: 0.08, green: 0.08, blue: 0.08).opacity(0.7)  // Changed to darker and more transparent
    private let centerColor = Color(red: 0.05, green: 0.05, blue: 0.05)  // Fully opaque dark background
    private let subMenuBgColor = Color(red: 0.10, green: 0.10, blue: 0.10).opacity(0.75)  // Changed to darker and more transparent
    
    var body: some View {
        GeometryReader { geometry in
            let centerX = geometry.size.width / 2
            let centerY = geometry.size.height / 2
            
            ZStack {
                // Circular wheel background with segments
                wheelBackground(centerX: centerX, centerY: centerY)
                
                // Highlighted slice backgrounds (drawn before separators)
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    let isHovered = hoveredItemId == item.id
                    if isHovered {
                        sliceHighlight(
                            centerX: centerX,
                            centerY: centerY,
                            index: index,
                            totalItems: items.count
                        )
                    }
                }
                
                // Separator lines between items (pie slice dividers)
                ForEach(0..<items.count, id: \.self) { index in
                    let angle = separatorAngleForIndex(index, totalItems: items.count)
                    
                    Path { path in
                        let startX = centerX + innerRadius * cos(angle)
                        let startY = centerY + innerRadius * sin(angle)
                        let endX = centerX + outerRadius * cos(angle)
                        let endY = centerY + outerRadius * sin(angle)
                        path.move(to: CGPoint(x: startX, y: startY))
                        path.addLine(to: CGPoint(x: endX, y: endY))
                    }
                    .stroke(Color.white.opacity(0.3), lineWidth: 1)
                }
                
                // Single interactive layer for all slices to avoid frame overlap
                Color.clear
                    .frame(width: outerRadius * 2, height: outerRadius * 2)
                    .contentShape(Circle())
                    .position(x: centerX, y: centerY)
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location):
                            // Calculate which slice is being hovered
                            let dx = location.x - centerX
                            let dy = location.y - centerY
                            let distance = sqrt(dx * dx + dy * dy)
                            
                            // Check if within ring area
                            if distance >= innerRadius && distance <= outerRadius {
                                let sliceIndex = sliceIndex(dx: dx, dy: dy, itemCount: items.count)
                                
                                if sliceIndex < items.count {
                                    let item = items[sliceIndex]
                                    if hoveredItemId != item.id {
                                        handleMainItemHover(itemId: item.id, isHovering: true)
                                    }
                                }
                            } else {
                                // Outside ring area
                                if hoveredItemId != nil {
                                    handleMainItemHover(itemId: hoveredItemId!, isHovering: false)
                                }
                            }
                        case .ended:
                            if let currentId = hoveredItemId {
                                handleMainItemHover(itemId: currentId, isHovering: false)
                            }
                        }
                    }
                    .onTapGesture { location in
                        // Calculate which slice was clicked
                        let dx = location.x - centerX
                        let dy = location.y - centerY
                        let distance = sqrt(dx * dx + dy * dy)
                        
                        if distance >= innerRadius && distance <= outerRadius {
                            let sliceIndex = sliceIndex(dx: dx, dy: dy, itemCount: items.count)
                            
                            if sliceIndex < items.count {
                                items[sliceIndex].action()
                                withAnimation(.easeOut(duration: 0.2)) {
                                    isVisible = false
                                }
                            }
                        }
                    }
                
                // Invisible accessibility elements for each slice (for UI testing)
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    let isHovered = hoveredItemId == item.id
                    
                    sliceButtonArea(
                        centerX: centerX,
                        centerY: centerY,
                        index: index,
                        totalItems: items.count
                    )
                    .accessibilityElement()
                    .accessibilityLabel(item.label)
                    .accessibilityValue(isHovered ? "hovered" : "not hovered")
                    .accessibilityAddTraits(isHovered ? [.isSelected, .isButton] : [.isButton])
                    .allowsHitTesting(false)
                }
                
                // Text labels rendered separately on top (non-interactive)
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    let angle = angleForIndex(index, totalItems: items.count)
                    let isHovered = hoveredItemId == item.id
                    let itemRadius = (innerRadius + outerRadius) / 2 + 10
                    
                    menuItemView(item: item, isHovered: isHovered)
                        .allowsHitTesting(false)
                        .position(
                            x: centerX + itemRadius * cos(angle),
                            y: centerY + itemRadius * sin(angle)
                        )
                }
                
                // Center circle with "Close" text - rendered above interactive layer
                Button(action: {
                    withAnimation(.easeOut(duration: 0.2)) {
                        isVisible = false
                    }
                }) {
                    ZStack {
                        Circle()
                            .fill(centerColor)
                            .frame(width: innerRadius * 2, height: innerRadius * 2)
                        
                        Text("Close")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white.opacity(0.8))
                    }
                }
                .buttonStyle(PlainButtonStyle())
                .position(x: centerX, y: centerY)
                .accessibilityLabel("Close menu")
                .zIndex(100) // Ensure it's above everything else
            }
            .overlay(
                // Sub-menu items rendered in overlay with proper positioning
                GeometryReader { geometry in
                    let centerX = geometry.size.width / 2
                    let centerY = geometry.size.height / 2
                    
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        let isHovered = hoveredItemId == item.id
                        
                        if isHovered && !item.subItems.isEmpty {
                            ForEach(Array(item.subItems.enumerated()), id: \.element.id) { subIndex, subItem in
                                let subAngle = subMenuAngle(mainIndex: index, subIndex: subIndex, totalMainItems: items.count, totalSubItems: item.subItems.count)
                                let isSubItemHovered = hoveredSubItemId == subItem.id
                                
                                // Calculate position from center
                                let subX = centerX + subMenuRadius * cos(subAngle)
                                let subY = centerY + subMenuRadius * sin(subAngle)
                                
                                Button(action: {
                                    subItem.action()
                                    withAnimation(.easeOut(duration: 0.2)) {
                                        isVisible = false
                                    }
                                }) {
                                    VStack(spacing: 4) {
                                        Text(subItem.label.uppercased())
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundColor(isSubItemHovered ? .white : .white.opacity(0.8))
                                            .shadow(color: isSubItemHovered ? .white.opacity(0.4) : .clear, radius: 3)
                                    }
                                    .padding(10)
                                    .background(
                                        Circle()
                                            .fill(subMenuBgColor)
                                            .frame(width: subItemSize + 16, height: subItemSize + 16)
                                    )
                                    .scaleEffect(isSubItemHovered ? subItemHoverScale : 1.0)
                                }
                                .buttonStyle(PlainButtonStyle())
                                .onHover { hovering in
                                    withAnimation(.easeInOut(duration: 0.15)) {
                                        hoveredSubItemId = hovering ? subItem.id : nil
                                    }
                                    handleSubmenuHover(itemId: item.id, isHovering: hovering)
                                }
                                .position(x: subX, y: subY)
                                .transition(.scale.combined(with: .opacity))
                            }
                        }
                    }
                }
            )
        }
        .frame(width: subMenuRadius * 2 + viewPadding, height: subMenuRadius * 2 + viewPadding)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: hoveredItemId)
        .onDisappear {
            // Clean up work item to prevent memory leaks
            hoverWorkItem?.cancel()
        }
    }
    
    @ViewBuilder
    private func sliceHighlight(centerX: CGFloat, centerY: CGFloat, index: Int, totalItems: Int) -> some View {
        let startAngle = angleForIndex(index, totalItems: totalItems) - (.pi / CGFloat(totalItems))
        let endAngle = angleForIndex(index, totalItems: totalItems) + (.pi / CGFloat(totalItems))
        
        Path { path in
            path.move(to: CGPoint(x: centerX, y: centerY))
            path.addArc(
                center: CGPoint(x: centerX, y: centerY),
                radius: outerRadius,
                startAngle: Angle(radians: Double(startAngle)),
                endAngle: Angle(radians: Double(endAngle)),
                clockwise: false
            )
            path.closeSubpath()
            
            // Cut out inner circle to create ring slice
            path.move(to: CGPoint(x: centerX, y: centerY))
            path.addArc(
                center: CGPoint(x: centerX, y: centerY),
                radius: innerRadius,
                startAngle: Angle(radians: Double(startAngle)),
                endAngle: Angle(radians: Double(endAngle)),
                clockwise: false
            )
            path.closeSubpath()
        }
        .fill(Color.white.opacity(0.15))
        .transition(.opacity)
    }
    
    @ViewBuilder
    private func sliceButtonArea(centerX: CGFloat, centerY: CGFloat, index: Int, totalItems: Int) -> some View {
        let startAngle = angleForIndex(index, totalItems: totalItems) - (.pi / CGFloat(totalItems))
        let endAngle = angleForIndex(index, totalItems: totalItems) + (.pi / CGFloat(totalItems))
        
        // Create a ring slice shape (donut segment) from innerRadius to outerRadius
        Path { path in
            // Start at inner radius
            let innerStartX = centerX + innerRadius * cos(startAngle)
            let innerStartY = centerY + innerRadius * sin(startAngle)
            path.move(to: CGPoint(x: innerStartX, y: innerStartY))
            
            // Arc along outer radius
            let outerStartX = centerX + outerRadius * cos(startAngle)
            let outerStartY = centerY + outerRadius * sin(startAngle)
            path.addLine(to: CGPoint(x: outerStartX, y: outerStartY))
            path.addArc(
                center: CGPoint(x: centerX, y: centerY),
                radius: outerRadius,
                startAngle: Angle(radians: Double(startAngle)),
                endAngle: Angle(radians: Double(endAngle)),
                clockwise: false
            )
            
            // Line back to inner radius
            let innerEndX = centerX + innerRadius * cos(endAngle)
            let innerEndY = centerY + innerRadius * sin(endAngle)
            path.addLine(to: CGPoint(x: innerEndX, y: innerEndY))
            
            // Arc along inner radius (backwards)
            path.addArc(
                center: CGPoint(x: centerX, y: centerY),
                radius: innerRadius,
                startAngle: Angle(radians: Double(endAngle)),
                endAngle: Angle(radians: Double(startAngle)),
                clockwise: true
            )
            
            path.closeSubpath()
        }
        .fill(Color.clear)  // Invisible but still captures events
        .contentShape(Path { path in
            // Same shape for contentShape to ensure proper hit testing
            let innerStartX = centerX + innerRadius * cos(startAngle)
            let innerStartY = centerY + innerRadius * sin(startAngle)
            path.move(to: CGPoint(x: innerStartX, y: innerStartY))
            
            let outerStartX = centerX + outerRadius * cos(startAngle)
            let outerStartY = centerY + outerRadius * sin(startAngle)
            path.addLine(to: CGPoint(x: outerStartX, y: outerStartY))
            path.addArc(
                center: CGPoint(x: centerX, y: centerY),
                radius: outerRadius,
                startAngle: Angle(radians: Double(startAngle)),
                endAngle: Angle(radians: Double(endAngle)),
                clockwise: false
            )
            
            let innerEndX = centerX + innerRadius * cos(endAngle)
            let innerEndY = centerY + innerRadius * sin(endAngle)
            path.addLine(to: CGPoint(x: innerEndX, y: innerEndY))
            path.addArc(
                center: CGPoint(x: centerX, y: centerY),
                radius: innerRadius,
                startAngle: Angle(radians: Double(endAngle)),
                endAngle: Angle(radians: Double(startAngle)),
                clockwise: true
            )
            
            path.closeSubpath()
        })
    }
    
    @ViewBuilder
    private func wheelBackground(centerX: CGFloat, centerY: CGFloat) -> some View {
        // Outer wheel ring (dark purple/blue like reference)
        // Using layered circles - outer circle with inner cutout effect
        Circle()
            .fill(wheelColor)
            .frame(width: outerRadius * 2, height: outerRadius * 2)
            .position(x: centerX, y: centerY)
        
        // Inner cutout - darker center circle
        Circle()
            .fill(centerColor)
            .frame(width: innerRadius * 2, height: innerRadius * 2)
            .position(x: centerX, y: centerY)
    }
    
    @ViewBuilder
    private func menuItemView(item: RadialMenuItem, isHovered: Bool) -> some View {
        // Icon temporarily hidden per user feedback - only show text
        let labelColor: Color = isHovered ? .white : Color.white.opacity(0.6)
        
        // Only text, no icon (temporarily removed)
        VStack(spacing: 4) {
            Text(item.label.uppercased())
                .font(.system(size: 11, weight: .semibold))  // Slightly larger since no icon
                .foregroundColor(labelColor)
                .shadow(color: isHovered ? .white.opacity(0.4) : .clear, radius: 3)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(width: 80)
        }
        .scaleEffect(isHovered ? 1.1 : 1.0)
    }
    
    private func angleForIndex(_ index: Int, totalItems: Int) -> CGFloat {
        let startAngle: CGFloat = -.pi / 2 // Start from top
        let angleStep = (2 * .pi) / CGFloat(totalItems)
        return startAngle + angleStep * CGFloat(index)
    }
    
    // Separator lines go between items - positioned at the midpoint between adjacent items
    // The -0.5 offset ensures separators divide the wheel into segments, not point at items
    private func separatorAngleForIndex(_ index: Int, totalItems: Int) -> CGFloat {
        let startAngle: CGFloat = -.pi / 2 // Start from top
        let angleStep = (2 * .pi) / CGFloat(totalItems)
        // Offset by -0.5 to place separator between item[index-1] and item[index]
        return startAngle + angleStep * (CGFloat(index) - 0.5)
    }
    
    private func subMenuAngle(mainIndex: Int, subIndex: Int, totalMainItems: Int, totalSubItems: Int) -> CGFloat {
        let mainAngle = angleForIndex(mainIndex, totalItems: totalMainItems)
        // Center the single sub-item on the main angle
        guard totalSubItems > 1 else {
            return mainAngle
        }
        // Use fixed spacing between items and center them around the main angle
        let totalSpread = subMenuItemSpacing * CGFloat(totalSubItems - 1)
        let startOffset = -totalSpread / 2
        return mainAngle + startOffset + subMenuItemSpacing * CGFloat(subIndex)
    }

    /// Converts a delta-position (dx, dy) relative to the wheel center into a slice index.
    /// Assumes the wheel starts at the top (−π/2) and advances clockwise.
    private func sliceIndex(dx: CGFloat, dy: CGFloat, itemCount: Int) -> Int {
        var angle = atan2(dy, dx)
        let startAngle: CGFloat = -.pi / 2
        angle = angle - startAngle
        while angle < 0 { angle += 2 * .pi }
        while angle >= 2 * .pi { angle -= 2 * .pi }
        let sliceAngle = (2 * .pi) / CGFloat(itemCount)
        return Int((angle + sliceAngle / 2) / sliceAngle) % itemCount
    }

    // MARK: - Hover Handling Methods
    private func handleMainItemHover(itemId: UUID, isHovering: Bool) {
        // Cancel any pending work item
        hoverWorkItem?.cancel()
        hoverWorkItem = nil
        
        if isHovering {
            // Immediately show submenu when hovering over main item
            withAnimation(.easeInOut(duration: 0.15)) {
                hoveredItemId = itemId
                isHoveringSubmenu = false
            }
        } else {
            // Delay hiding to allow mouse to move to submenu
            let workItem = DispatchWorkItem {
                // Only hide if not hovering over submenu
                if !self.isHoveringSubmenu {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        self.hoveredItemId = nil
                    }
                }
            }
            hoverWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + hoverDelaySeconds, execute: workItem)
        }
    }
    
    private func handleSubmenuHover(itemId: UUID, isHovering: Bool) {
        // Cancel any pending work item
        hoverWorkItem?.cancel()
        hoverWorkItem = nil
        
        if isHovering {
            // Keep submenu visible when hovering over it
            withAnimation(.easeInOut(duration: 0.15)) {
                hoveredItemId = itemId
                isHoveringSubmenu = true
            }
        } else {
            // Delay hiding when leaving submenu
            isHoveringSubmenu = false
            let workItem = DispatchWorkItem {
                if !self.isHoveringSubmenu {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        self.hoveredItemId = nil
                    }
                }
            }
            hoverWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + hoverDelaySeconds, execute: workItem)
        }
    }
}

// MARK: - Content View
struct ContentView: View {
    @State private var showRadialMenu = false
    @State private var menuPosition: CGPoint = .zero
    @State private var localEventMonitor: Any?
    @State private var windowSize: CGSize = .zero
    @ObservedObject var appSettings = AppSettings.shared
    
    // Sample menu items with sub-items (8 items like reference)
    let menuItems: [RadialMenuItem] = [
        RadialMenuItem(icon: "checkmark", label: "Yes") {
            print("Yes action")
        },
        RadialMenuItem(icon: "arrow.right", label: "Going In", subItems: [
            SubMenuItem(icon: "figure.walk", label: "Walk") { print("Walk") },
            SubMenuItem(icon: "figure.run", label: "Run") { print("Run") }
        ]) {
            print("Going In action")
        },
        RadialMenuItem(icon: "timer", label: "Countdown", subItems: [
            SubMenuItem(icon: "3.circle", label: "3 Sec") { print("3 Sec") },
            SubMenuItem(icon: "5.circle", label: "5 Sec") { print("5 Sec") },
            SubMenuItem(icon: "10.circle", label: "10 Sec") { print("10 Sec") }
        ]) {
            print("Countdown action")
        },
        RadialMenuItem(icon: "shield.fill", label: "Defending") {
            print("Defending action")
        },
        RadialMenuItem(icon: "arrow.uturn.backward", label: "Fall Back") {
            print("Fall Back action")
        },
        RadialMenuItem(icon: "arrow.right.circle", label: "Go") {
            print("Go action")
        },
        RadialMenuItem(icon: "xmark", label: "No") {
            print("No action")
        },
        RadialMenuItem(icon: "figure.walk", label: "On My Way", subItems: [
            SubMenuItem(icon: "car.fill", label: "By Car") { print("By Car") },
            SubMenuItem(icon: "figure.run", label: "Running") { print("Running") }
        ]) {
            print("On My Way action")
        }
    ]
    
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                // Main content
                VStack {
                    Image(systemName: "globe")
                        .imageScale(.large)
                        .foregroundStyle(.tint)
                    Text("Press \(appSettings.wheelHotkeyDisplay) to show radial menu")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                
                // Radial menu overlay
                if showRadialMenu {
                    Color.black.opacity(0.2)
                        .ignoresSafeArea()
                        .onTapGesture {
                            withAnimation(.easeOut(duration: 0.2)) {
                                showRadialMenu = false
                            }
                        }
                    
                    RadialMenuView(items: menuItems, isVisible: $showRadialMenu)
                        .position(menuPosition)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear {
                windowSize = geometry.size
                setupKeyboardMonitor()
            }
            .onDisappear {
                removeKeyboardMonitor()
            }
            .onChange(of: geometry.size) { _, newSize in
                windowSize = newSize
            }
        }
    }
    
    private func setupKeyboardMonitor() {
        // Use local monitor to capture key events when app is active
        localEventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Check for customizable wheel hotkey
            if appSettings.matchesWheelHotkey(event) {
                // Get mouse location
                let mouseLocation = NSEvent.mouseLocation
                
                // Convert screen coordinates to window coordinates
                if let window = NSApplication.shared.keyWindow {
                    let windowFrame = window.frame
                    let localX = mouseLocation.x - windowFrame.origin.x
                    let localY = windowFrame.height - (mouseLocation.y - windowFrame.origin.y)
                    
                    menuPosition = CGPoint(x: localX, y: localY)
                } else {
                    menuPosition = CGPoint(x: windowSize.width / 2, y: windowSize.height / 2)
                }
                
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    showRadialMenu = true
                }
                return nil // Consume the event
            }
            
            // ESC to close
            if event.keyCode == 53 && showRadialMenu {
                withAnimation(.easeOut(duration: 0.2)) {
                    showRadialMenu = false
                }
                return nil // Consume the event
            }
            
            return event // Pass through other events
        }
    }
    
    private func removeKeyboardMonitor() {
        if let monitor = localEventMonitor {
            NSEvent.removeMonitor(monitor)
            localEventMonitor = nil
        }
    }
}

#Preview {
    ContentView()
        .frame(width: 600, height: 400)
}
