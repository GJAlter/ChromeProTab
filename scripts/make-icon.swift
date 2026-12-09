// 앱 아이콘(Resources/AppIcon.icns)과 README 용 이미지(docs/images/icon.png)를 만든다. 사용: swift scripts/make-icon.swift
// 1024 기준 좌표(위쪽 원점)로 그리며, 크기가 작아질수록 디테일을 줄인 모양을 쓴다.
import AppKit

enum Variant { case large, medium, small }

let red = NSColor(srgbRed: 0xEA / 255, green: 0x43 / 255, blue: 0x35 / 255, alpha: 1)
let yellow = NSColor(srgbRed: 0xFB / 255, green: 0xBC / 255, blue: 0x04 / 255, alpha: 1)
let green = NSColor(srgbRed: 0x34 / 255, green: 0xA8 / 255, blue: 0x53 / 255, alpha: 1)
let blue = NSColor(srgbRed: 0x42 / 255, green: 0x85 / 255, blue: 0xF4 / 255, alpha: 1)
let profileColors = [red, yellow, green, blue]

func hex(_ value: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255, blue: CGFloat(value & 0xFF) / 255, alpha: alpha)
}

func roundedRect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
}

func circle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) -> NSBezierPath {
    NSBezierPath(ovalIn: NSRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
}

func draw(_ variant: Variant) {
    let background = roundedRect(100, 100, 824, 824, 185)
    if variant == .large {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
        shadow.shadowOffset = NSSize(width: 0, height: -12) // 뒤집힌 좌표라 아래로 떨어진다
        shadow.shadowBlurRadius = 28
        shadow.set()
        hex(0x18191C).setFill()
        background.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(starting: hex(0x2B2D31), ending: hex(0x18191C))!.draw(in: background, angle: 90)
    } else {
        hex(0x222427).setFill()
        background.fill()
    }

    switch variant {
    case .large:
        let frame = roundedRect(236, 236, 552, 552, 56)
        frame.lineWidth = 20
        hex(0x3A3D43).setStroke()
        frame.stroke()
        hex(0x2F3237).setFill()
        roundedRect(236, 236, 196, 552, 56).fill()
        for (index, color) in profileColors.enumerated() {
            let cy = 320 + CGFloat(index) * 118
            color.setFill()
            circle(300, cy, 30).fill()
            hex(0x5A5E66).setFill()
            roundedRect(350, cy - 15, 54, 30, 15).fill()
        }
        blue.withAlphaComponent(0.9).setFill()
        roundedRect(476, 300, 250, 36, 18).fill()
        hex(0x4A4E55).setFill()
        roundedRect(476, 370, 200, 24, 12).fill()
        roundedRect(476, 420, 230, 24, 12).fill()
    case .medium:
        hex(0x2F3237).setFill()
        roundedRect(236, 236, 196, 552, 56).fill()
        for (index, color) in profileColors.enumerated() {
            color.setFill()
            circle(334, 320 + CGFloat(index) * 118, 44).fill()
        }
        let window = roundedRect(476, 236, 312, 552, 56)
        window.lineWidth = 28
        hex(0x4A4E55).setStroke()
        window.stroke()
    case .small:
        for (index, color) in profileColors.enumerated() {
            color.setFill()
            circle(334, 300 + CGFloat(index) * 140, 62).fill()
        }
        let window = roundedRect(490, 236, 300, 552, 60)
        window.lineWidth = 40
        hex(0x5A5E66).setStroke()
        window.stroke()
    }
}

func png(pixels: Int) -> Data {
    let variant: Variant = pixels <= 32 ? .small : pixels <= 64 ? .medium : .large
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: pixels, height: pixels)
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    let scale = CGFloat(pixels) / 1024
    let transform = NSAffineTransform()
    transform.translateX(by: 0, yBy: CGFloat(pixels))
    transform.scaleX(by: scale, yBy: -scale) // SVG 처럼 위쪽 원점으로 그린다
    transform.concat()
    draw(variant)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconset = root.appendingPathComponent("build/AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    try png(pixels: points).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    try png(pixels: points * 2).write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
try png(pixels: 1024).write(to: root.appendingPathComponent("build/AppIcon-1024.png"))
try FileManager.default.createDirectory(at: root.appendingPathComponent("docs/images"), withIntermediateDirectories: true)
try png(pixels: 512).write(to: root.appendingPathComponent("docs/images/icon.png")) // README 용

let resources = root.appendingPathComponent("Resources")
try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", resources.appendingPathComponent("AppIcon.icns").path]
try iconutil.run()
iconutil.waitUntilExit()
print(iconutil.terminationStatus == 0 ? "wrote Resources/AppIcon.icns" : "iconutil failed")
