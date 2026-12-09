import AppKit

/// 메뉴바 아이콘. 앱 아이콘(세로 패널 + 프로필 색 점 네 개)을 18pt 로 줄인 모양이다.
/// colored 이면 테두리는 메뉴바 글자색을 따르고 점만 색을 쓴다. 아니면 전체를 단색(template)으로 그려 macOS 가 색을 정한다.
enum MenuBarIcon {
    private static let dotColors: [NSColor] = [
        NSColor(srgbRed: 0xEA / 255, green: 0x43 / 255, blue: 0x35 / 255, alpha: 1),
        NSColor(srgbRed: 0xFB / 255, green: 0xBC / 255, blue: 0x04 / 255, alpha: 1),
        NSColor(srgbRed: 0x34 / 255, green: 0xA8 / 255, blue: 0x53 / 255, alpha: 1),
        NSColor(srgbRed: 0x42 / 255, green: 0x85 / 255, blue: 0xF4 / 255, alpha: 1),
    ]

    static func image(colored: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            // 그리는 시점의 외형(밝은/어두운 메뉴바)에 맞는 글자색을 쓴다.
            let ink: NSColor = colored ? .labelColor : .black
            let frame = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 2.5, width: 15, height: 13), xRadius: 3.2, yRadius: 3.2)
            frame.lineWidth = 1.4
            ink.setStroke()
            frame.stroke()

            ink.withAlphaComponent(colored ? 0.85 : 1).setFill()
            NSRect(x: 7.4, y: 3.2, width: 1.2, height: 11.6).fill() // 패널과 창의 경계

            for (index, color) in dotColors.enumerated() {
                (colored ? color : .black).setFill()
                NSBezierPath(ovalIn: NSRect(x: 3.5, y: 4.3 + CGFloat(index) * 2.5, width: 2.0, height: 2.0)).fill()
            }
            return true
        }
        image.isTemplate = !colored
        image.accessibilityDescription = "ChromeProTab"
        return image
    }
}
