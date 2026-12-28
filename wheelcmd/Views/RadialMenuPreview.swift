//
//  RadialMenuPreview.swift
//  wheelcmd
//
//  Preview component for radial menu configuration - matches actual menu design
//

import SwiftUI
import Foundation

struct RadialMenuPreview: View {
    @ObservedObject var configManager = ConfigurationManager.shared
    @State private var hoveredIndex: Int?
    let selectedBundleId: String?
    
    // Match actual radial menu constants
    private let outerRadius: CGFloat = 140
    private let innerRadius: CGFloat = 45
    private let subMenuRadius: CGFloat = 220
    private let iconSize: CGFloat = 28
    
    // Match actual colors
    private let wheelColor = Color(red: 0.08, green: 0.08, blue: 0.08).opacity(0.7)
    private let centerColor = Color(red: 0.05, green: 0.05, blue: 0.05)
    private let subMenuBgColor = Color(red: 0.10, green: 0.10, blue: 0.10).opacity(0.75)
    
    var menuItems: [MenuItemConfig] {
        let items: [MenuItemConfig]
        if let bundleId = selectedBundleId,
           let appConfig = configManager.getAppConfiguration(bundleIdentifier: bundleId) {
            items = appConfig.menuItems
        } else {
            items = configManager.menuItems
        }
        return items.sorted(by: { $0.order < $1.order })
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("Preview")
                    .font(.headline)
                Spacer()
                Text("\(menuItems.count) items")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding()
            
            Divider()
            
            // Preview area - matches actual menu size
            GeometryReader { geometry in
                let centerX = geometry.size.width / 2
                let centerY = geometry.size.height / 2
                
                ZStack {
                    // Background
                    Color(.windowBackgroundColor)
                    
                    if !menuItems.isEmpty {
                        // Radial menu visualization
                        // Wheel background (ring shape)
                        Circle()
                            .fill(wheelColor)
                            .frame(width: outerRadius * 2, height: outerRadius * 2)
                            .position(x: centerX, y: centerY)
                        
                        // Highlighted slices
                        ForEach(Array(menuItems.enumerated()), id: \.element.id) { index, item in
                            if hoveredIndex == index {
                                sliceHighlight(index: index, total: menuItems.count, centerX: centerX, centerY: centerY)
                            }
                        }
                        
                        // Separator lines between items
                        ForEach(0..<menuItems.count, id: \.self) { index in
                            let angle = separatorAngleForIndex(index, total: menuItems.count)
                            
                            Path { path in
                                let startX = centerX + innerRadius * CGFloat(Darwin.cos(Double(angle)))
                                let startY = centerY + innerRadius * CGFloat(Darwin.sin(Double(angle)))
                                let endX = centerX + outerRadius * CGFloat(Darwin.cos(Double(angle)))
                                let endY = centerY + outerRadius * CGFloat(Darwin.sin(Double(angle)))
                                path.move(to: CGPoint(x: startX, y: startY))
                                path.addLine(to: CGPoint(x: endX, y: endY))
                            }
                            .stroke(Color.white.opacity(0.3), lineWidth: 1)
                        }
                        
                        // Inner circle cutout
                        Circle()
                            .fill(centerColor)
                            .frame(width: innerRadius * 2, height: innerRadius * 2)
                            .position(x: centerX, y: centerY)
                        
                        // Single interactive layer for hover detection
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
                                        // Calculate angle from center
                                        var angle = atan2(dy, dx)
                                        
                                        // Adjust angle to start from top (-π/2) and convert to 0...2π range
                                        let startAngle: CGFloat = -.pi / 2
                                        angle = angle - startAngle
                                        
                                        // Normalize angle to 0...2π
                                        while angle < 0 { angle += 2 * .pi }
                                        while angle >= 2 * .pi { angle -= 2 * .pi }
                                        
                                        // Calculate slice index
                                        let sliceAngle = (2 * .pi) / CGFloat(menuItems.count)
                                        let sliceIndex = Int((angle + sliceAngle / 2) / sliceAngle) % menuItems.count
                                        
                                        if sliceIndex < menuItems.count {
                                            hoveredIndex = sliceIndex
                                        }
                                    } else {
                                        // Outside ring area
                                        hoveredIndex = nil
                                    }
                                case .ended:
                                    hoveredIndex = nil
                                }
                            }
                        
                        // Menu item labels (non-interactive)
                        ForEach(Array(menuItems.enumerated()), id: \.element.id) { index, item in
                            let angle = angleForIndex(index, total: menuItems.count)
                            let isHovered = hoveredIndex == index
                            let itemRadius = (innerRadius + outerRadius) / 2 + 10
                            
                            menuItemView(item: item, isHovered: isHovered)
                                .allowsHitTesting(false)
                                .position(
                                    x: centerX + itemRadius * CGFloat(Darwin.cos(Double(angle))),
                                    y: centerY + itemRadius * CGFloat(Darwin.sin(Double(angle)))
                                )
                        }
                        
                        // Center circle with icon
                        ZStack {
                            Circle()
                                .stroke(Color.accentColor, lineWidth: 2)
                                .frame(width: innerRadius * 2, height: innerRadius * 2)
                            
                            Image(systemName: "circle.grid.cross")
                                .font(.system(size: 20))
                                .foregroundColor(.accentColor)
                        }
                        .position(x: centerX, y: centerY)
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: "circle.dashed")
                                .font(.system(size: 48))
                                .foregroundColor(.secondary)
                            Text("No menu items")
                                .font(.headline)
                                .foregroundColor(.secondary)
                            Text("Add items to see preview")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .frame(width: geometry.size.width, height: geometry.size.height)
                    }
                }
                .overlay(
                    // Sub-menu items overlay
                    GeometryReader { geometry in
                        let centerX = geometry.size.width / 2
                        let centerY = geometry.size.height / 2
                        
                        if let hoveredIdx = hoveredIndex, hoveredIdx < menuItems.count {
                            let hoveredItem = menuItems[hoveredIdx]
                            
                            if !hoveredItem.subItems.isEmpty {
                                ForEach(Array(hoveredItem.subItems.enumerated()), id: \.element.id) { subIndex, subItem in
                                    let subAngle = subMenuAngle(mainIndex: hoveredIdx, subIndex: subIndex, totalMainItems: menuItems.count, totalSubItems: hoveredItem.subItems.count)
                                    
                                    let subX = centerX + subMenuRadius * CGFloat(Darwin.cos(Double(subAngle)))
                                    let subY = centerY + subMenuRadius * CGFloat(Darwin.sin(Double(subAngle)))
                                    
                                    VStack(spacing: 4) {
                                        Text(subItem.label.uppercased())
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundColor(.white.opacity(0.8))
                                            .multilineTextAlignment(.center)
                                            .lineLimit(2)
                                    }
                                    .padding(10)
                                    .background(
                                        Circle()
                                            .fill(subMenuBgColor)
                                            .frame(width: 60, height: 60)
                                    )
                                    .position(x: subX, y: subY)
                                    .transition(.scale.combined(with: .opacity))
                                }
                            }
                        }
                    }
                )
            }
            
            Divider()
            
            // Info
            VStack(alignment: .leading, spacing: 8) {
                Text("Live Preview")
                    .font(.caption)
                    .fontWeight(.semibold)
                Text("Hover over items to highlight. Actual menu appears at cursor.")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            .padding()
        }
        .background(Color(.controlBackgroundColor))
    }
    
    @ViewBuilder
    private func menuItemView(item: MenuItemConfig, isHovered: Bool) -> some View {
        let labelColor: Color = isHovered ? .white : Color.white.opacity(0.6)
        
        VStack(spacing: 4) {
            Text(item.label.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(labelColor)
                .shadow(color: isHovered ? .white.opacity(0.4) : .clear, radius: 3)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(width: 80)
        }
        .scaleEffect(isHovered ? 1.1 : 1.0)
        .animation(.easeInOut(duration: 0.2), value: isHovered)
    }
    
    @ViewBuilder
    private func sliceHighlight(index: Int, total: Int, centerX: CGFloat, centerY: CGFloat) -> some View {
        let startAngle = angleForIndex(index, total: total) - (.pi / CGFloat(total))
        let endAngle = angleForIndex(index, total: total) + (.pi / CGFloat(total))
        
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
        }
        .fill(Color.white.opacity(0.15))
    }
    
    private func angleForIndex(_ index: Int, total: Int) -> CGFloat {
        let startAngle: CGFloat = -.pi / 2 // Start from top
        let angleStep = (2 * .pi) / CGFloat(total)
        return startAngle + angleStep * CGFloat(index)
    }
    
    private func separatorAngleForIndex(_ index: Int, total: Int) -> CGFloat {
        let startAngle: CGFloat = -.pi / 2
        let angleStep = (2 * .pi) / CGFloat(total)
        return startAngle + angleStep * (CGFloat(index) - 0.5)
    }
    
    private func subMenuAngle(mainIndex: Int, subIndex: Int, totalMainItems: Int, totalSubItems: Int) -> CGFloat {
        let mainAngle = angleForIndex(mainIndex, total: totalMainItems)
        let subMenuItemSpacing: CGFloat = .pi / 8 // 22.5 degrees spacing
        let totalSpan = subMenuItemSpacing * CGFloat(totalSubItems - 1)
        let startOffset = -totalSpan / 2
        return mainAngle + startOffset + (subMenuItemSpacing * CGFloat(subIndex))
    }}