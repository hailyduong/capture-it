#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    // Top-left coordinate space
    ctx.translateBy(x: 0, y: s)
    ctx.scaleBy(x: 1, y: -1)

    // macOS icon safe inset (~8.5% margin)
    let margin = s * 0.085
    let cardRect = CGRect(x: margin, y: margin, width: s - margin * 2, height: s - margin * 2)
    let cornerRadius = cardRect.width * 0.225
    let squircle = CGPath(roundedRect: cardRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Soft outer shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: s * 0.02), blur: s * 0.035, color: CGColor(gray: 0, alpha: 0.28))
    ctx.setFillColor(CGColor(red: 0.12, green: 0.48, blue: 0.98, alpha: 1))
    ctx.addPath(squircle)
    ctx.fillPath()
    ctx.restoreGState()

    // Flat modern bluish gradient background (vibrant sky-blue to deep cobalt)
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()
    let gradColors = [
        CGColor(red: 0.14, green: 0.56, blue: 0.99, alpha: 1.0),
        CGColor(red: 0.15, green: 0.30, blue: 0.91, alpha: 1.0)
    ] as CFArray
    if let gradient = CGGradient(colorsSpace: colorSpace, colors: gradColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: cardRect.minX, y: cardRect.minY),
            end: CGPoint(x: cardRect.maxX, y: cardRect.maxY),
            options: []
        )
    }
    ctx.restoreGState()

    // Subtle inner highlight border
    ctx.saveGState()
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.22))
    ctx.setLineWidth(max(1, s * 0.012))
    ctx.addPath(squircle)
    ctx.strokePath()
    ctx.restoreGState()

    // Flat white viewfinder brackets
    let vfInset = cardRect.width * 0.22
    let vfRect = cardRect.insetBy(dx: vfInset, dy: vfInset)
    let arm = vfRect.width * 0.30
    let strokeW = max(1.5, s * 0.068)

    ctx.saveGState()
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.98))
    ctx.setLineWidth(strokeW)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    // Top-left
    ctx.move(to: CGPoint(x: vfRect.minX, y: vfRect.minY + arm))
    ctx.addLine(to: CGPoint(x: vfRect.minX, y: vfRect.minY))
    ctx.addLine(to: CGPoint(x: vfRect.minX + arm, y: vfRect.minY))

    // Top-right
    ctx.move(to: CGPoint(x: vfRect.maxX - arm, y: vfRect.minY))
    ctx.addLine(to: CGPoint(x: vfRect.maxX, y: vfRect.minY))
    ctx.addLine(to: CGPoint(x: vfRect.maxX, y: vfRect.minY + arm))

    // Bottom-right
    ctx.move(to: CGPoint(x: vfRect.maxX, y: vfRect.maxY - arm))
    ctx.addLine(to: CGPoint(x: vfRect.maxX, y: vfRect.maxY))
    ctx.addLine(to: CGPoint(x: vfRect.maxX - arm, y: vfRect.maxY))

    // Bottom-left
    ctx.move(to: CGPoint(x: vfRect.minX + arm, y: vfRect.maxY))
    ctx.addLine(to: CGPoint(x: vfRect.minX, y: vfRect.maxY))
    ctx.addLine(to: CGPoint(x: vfRect.minX, y: vfRect.maxY - arm))

    ctx.strokePath()
    ctx.restoreGState()

    // Center flat shutter / capture dot
    let centerDotR = vfRect.width * 0.16
    let centerDotRect = CGRect(
        x: vfRect.midX - centerDotR,
        y: vfRect.midY - centerDotR,
        width: centerDotR * 2,
        height: centerDotR * 2
    )
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.98))
    ctx.fillEllipse(in: centerDotRect)

    guard let cgImage = ctx.makeImage() else { return nil }
    let rep = NSBitmapImageRep(cgImage: cgImage)
    return rep.representation(using: .png, properties: [:])
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconsetURL = root.appendingPathComponent(".build/AppIcon.iconset", isDirectory: true)
try? FileManager.default.removeItem(at: iconsetURL)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

let specs: [(name: String, pixels: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for spec in specs {
    if let data = renderIcon(size: spec.pixels) {
        try data.write(to: iconsetURL.appendingPathComponent(spec.name))
    }
}

print("Generated iconset at \(iconsetURL.path)")
