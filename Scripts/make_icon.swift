#!/usr/bin/env swift
// Generates the WebhookMux app icon: a bright stem entering from the lower-left that
// splits into three branches ending in coloured nodes on a dark rounded square.
// Swift + AppKit/CoreGraphics only; no Python, no SF Symbols screenshots.
// Run from anywhere: `swift Scripts/make_icon.swift` (paths are relative to this file).

import AppKit
import CoreGraphics
import Foundation

let repoRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()   // Scripts
    .deletingLastPathComponent()   // repository root
let iconSet = repoRoot
    .appendingPathComponent("WebhookMux")
    .appendingPathComponent("Assets.xcassets")
    .appendingPathComponent("AppIcon.appiconset")

try FileManager.default.createDirectory(at: iconSet, withIntermediateDirectories: true)

private func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    NSColor(calibratedRed: r, green: g, blue: b, alpha: a).cgColor
}

private let canvas: CGFloat = 1024

private func roundedRect(_ rect: CGRect, radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

private func drawDesign(_ ctx: CGContext) {
    // Background: dark rounded square with a subtle top-to-bottom gradient.
    let bg = roundedRect(CGRect(x: 0, y: 0, width: canvas, height: canvas), radius: 224)
    ctx.saveGState()
    ctx.addPath(bg)
    ctx.clip()
    let colors = [color(0.09, 0.11, 0.16), color(0.04, 0.05, 0.09)] as CFArray
    if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
        ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: canvas), end: .zero, options: [])
    }
    ctx.restoreGState()
    ctx.setStrokeColor(color(1, 1, 1, 0.10))
    ctx.setLineWidth(5)
    ctx.addPath(bg)
    ctx.strokePath()

    let bright = color(0.36, 0.90, 0.94)

    // Stem entering from the lower-left, curving up to the split point.
    let stem = CGMutablePath()
    stem.move(to: CGPoint(x: 120, y: 780))
    stem.addCurve(to: CGPoint(x: 468, y: 512), control1: CGPoint(x: 250, y: 780), control2: CGPoint(x: 350, y: 560))
    ctx.setStrokeColor(bright)
    ctx.setLineWidth(54)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.addPath(stem)
    ctx.strokePath()

    // Three branches. The middle one continues straight; the others fan out.
    let branches: [(CGPoint, CGPoint, CGPoint, CGPoint)] = [
        (CGPoint(x: 468, y: 512), CGPoint(x: 580, y: 560), CGPoint(x: 650, y: 740), CGPoint(x: 800, y: 830)),
        (CGPoint(x: 468, y: 512), CGPoint(x: 620, y: 512), CGPoint(x: 760, y: 512), CGPoint(x: 876, y: 512)),
        (CGPoint(x: 468, y: 512), CGPoint(x: 580, y: 470), CGPoint(x: 650, y: 290), CGPoint(x: 796, y: 196)),
    ]
    for (start, c1, c2, end) in branches {
        let path = CGMutablePath()
        path.move(to: start)
        path.addCurve(to: end, control1: c1, control2: c2)
        ctx.setStrokeColor(bright)
        ctx.setLineWidth(42)
        ctx.addPath(path)
        ctx.strokePath()
    }

    // Split junction node (white) and three coloured endpoints.
    func dot(at p: CGPoint, radius: CGFloat, _ fill: CGColor) {
        ctx.setFillColor(fill)
        ctx.addArc(center: p, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
        ctx.fillPath()
    }
    dot(at: CGPoint(x: 468, y: 512), radius: 42, color(1, 1, 1))
    dot(at: CGPoint(x: 800, y: 830), radius: 62, color(0.99, 0.75, 0.27))   // amber
    dot(at: CGPoint(x: 876, y: 512), radius: 62, color(0.37, 0.92, 0.83))   // teal
    dot(at: CGPoint(x: 796, y: 196), radius: 62, color(0.75, 0.53, 0.99))   // violet
}

private func render(pixels: Int) throws {
    guard let ctx = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { throw NSError(domain: "make_icon", code: 1, userInfo: [NSLocalizedDescriptionKey: "CGContext failed"]) }
    ctx.scaleBy(x: CGFloat(pixels) / canvas, y: CGFloat(pixels) / canvas)
    drawDesign(ctx)
    guard let image = ctx.makeImage(),
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { throw NSError(domain: "make_icon", code: 2, userInfo: [NSLocalizedDescriptionKey: "PNG encoding failed"]) }
    try png.write(to: iconSet.appendingPathComponent("icon_\(pixels)x\(pixels).png"))
}

let entries: [(Int, String, String)] = [
    (16, "1x", "16x16"), (16, "2x", "16x16"),
    (32, "1x", "32x32"), (32, "2x", "32x32"),
    (128, "1x", "128x128"), (128, "2x", "128x128"),
    (256, "1x", "256x256"), (256, "2x", "256x256"),
    (512, "1x", "512x512"), (512, "2x", "512x512"),
]

// @1x and @2x entries can resolve to the same pixel size; render each size once.
for pixels in Set(entries.map { $0.0 * ($0.1 == "2x" ? 2 : 1) }).sorted() {
    try render(pixels: pixels)
}

var images: [[String: String]] = []
for (base, scale, size) in entries {
    let pixels = base * (scale == "2x" ? 2 : 1)
    images.append([
        "filename": "icon_\(pixels)x\(pixels).png",
        "idiom": "mac",
        "scale": scale,
        "size": size,
    ])
}
let manifest: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
var data = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
data.append(0x0A)
try data.write(to: iconSet.appendingPathComponent("Contents.json"))

print("Wrote \(entries.count) icon images to \(iconSet.path)")
