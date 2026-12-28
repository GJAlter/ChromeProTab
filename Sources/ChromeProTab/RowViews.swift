import AppKit
import ChromeProTabCore

final class ClickThroughTableView: NSTableView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var onMiddleClick: ((Int) -> Void)? // 휠 버튼을 누른 줄과 뗀 줄이 같을 때 부른다
    private var middleDownRow = -1

    override func otherMouseDown(with event: NSEvent) {
        guard event.buttonNumber == 2 else { return super.otherMouseDown(with: event) }
        middleDownRow = row(at: convert(event.locationInWindow, from: nil))
    }

    override func otherMouseUp(with event: NSEvent) {
        guard event.buttonNumber == 2 else { return super.otherMouseUp(with: event) }
        let row = row(at: convert(event.locationInWindow, from: nil))
        defer { middleDownRow = -1 }
        if row >= 0, row == middleDownRow { onMiddleClick?(row) }
    }
}

/// 한쪽에서 다른 쪽으로 옅어지는 배경. 프로필 색을 눈에 띄지 않게 깔 때 쓴다.
final class GradientView: NSView {
    private let gradient = CAGradientLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func makeBackingLayer() -> CALayer { gradient }

    var ignoresMouse = false // 목록 위에 겹쳐 깔 때 클릭을 가로채지 않게 한다

    override func hitTest(_ point: NSPoint) -> NSView? { ignoresMouse ? nil : super.hitTest(point) }

    var cornerRadius: CGFloat {
        get { gradient.cornerRadius }
        set { gradient.cornerRadius = newValue }
    }

    func setGradient(from start: NSColor?, to end: NSColor?, horizontal: Bool = true) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.colors = start.map { [$0.cgColor, (end ?? $0).cgColor] }
        gradient.startPoint = horizontal ? CGPoint(x: 0, y: 0.5) : CGPoint(x: 0.5, y: 1)
        gradient.endPoint = horizontal ? CGPoint(x: 1, y: 0.5) : CGPoint(x: 0.5, y: 0)
        CATransaction.commit()
    }
}

/// 패널 아래쪽의 높이 조절 손잡이. 이 앱은 활성 앱이 아니어서 창 가장자리에서 커서 모양이 바뀌지 않으므로 눈에 보이는 손잡이를 둔다.
final class ResizeGrip: NSView {
    private var startFrame = NSRect.zero
    private var startY: CGFloat = 0
    private var hovered = false { didSet { if hovered != oldValue { needsDisplay = true } } }
    private var tracking: NSTrackingArea?

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeUpDown) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.labelColor.withAlphaComponent(hovered ? 0.5 : 0.22).setFill()
        NSBezierPath(roundedRect: NSRect(x: bounds.midX - 18, y: bounds.midY - 2, width: 36, height: 4), xRadius: 2, yRadius: 2).fill()
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        startFrame = window.frame
        startY = NSEvent.mouseLocation.y
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window, let screen = window.screen ?? NSScreen.main else { return }
        let proposed = startFrame.minY + NSEvent.mouseLocation.y - startY
        let minY = max(min(proposed, startFrame.maxY - window.minSize.height), screen.visibleFrame.minY)
        window.setFrame(NSRect(x: startFrame.minX, y: minY, width: startFrame.width, height: startFrame.maxY - minY), display: true)
    }
}

/// Chrome 쪽 가장자리의 폭 조절 손잡이. 제목 표시줄 없는 패널은 가장자리를 끌어 폭을 바꿀 수 없어서 둔다.
final class WidthGrip: NSView {
    var growsFromLeft = false // 패널이 화면 오른쪽에 붙으면 왼쪽 가장자리에서 폭을 바꾼다
    private var startFrame = NSRect.zero
    private var startX: CGFloat = 0
    private var hovered = false { didSet { if hovered != oldValue { needsDisplay = true } } }
    private var tracking: NSTrackingArea?

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    override func draw(_ dirtyRect: NSRect) {
        guard hovered else { return }
        NSColor.labelColor.withAlphaComponent(0.35).setFill()
        let x = growsFromLeft ? bounds.minX + 2 : bounds.maxX - 4
        NSBezierPath(roundedRect: NSRect(x: x, y: bounds.midY - 18, width: 2, height: 36), xRadius: 1, yRadius: 1).fill()
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        startFrame = window.frame
        startX = NSEvent.mouseLocation.x
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window, let screen = window.screen ?? NSScreen.main else { return }
        let delta = NSEvent.mouseLocation.x - startX
        let limit = screen.visibleFrame.width / 2
        let width = min(max(startFrame.width + (growsFromLeft ? -delta : delta), window.minSize.width), limit)
        let x = growsFromLeft ? startFrame.maxX - width : startFrame.minX
        window.setFrame(NSRect(x: x, y: startFrame.minY, width: width, height: startFrame.height), display: true)
    }
}

final class FirstMouseButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class PanelRowView: NSTableRowView {
    /// 끄는 동안 놓을 프로필 구역을 한 덩어리로 보이게 하려고, 구역 안에서의 위치에 따라 모서리를 다르게 그린다.
    enum DropBand { case single, top, middle, bottom }

    var hoverable = false
    var dropHighlight: (color: NSColor, band: DropBand)? {
        didSet { needsDisplay = true }
    }
    var isDragSource = false {
        didSet { alphaValue = isDragSource ? 0.35 : 1 }
    }
    private var hovered = false {
        didSet {
            guard hovered != oldValue else { return }
            needsDisplay = true
            cell?.setHovered(hovered)
        }
    }
    private var tracking: NSTrackingArea?
    private var cell: PanelCellView? { subviews.compactMap { $0 as? PanelCellView }.first }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        // 패널은 키 윈도우가 아니어도 반응해야 한다.
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
        // 목록을 다시 그린 직후에는 마우스가 움직이지 않아도 그 아래 행이 강조돼야 한다.
        if let window { hovered = bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)) }
    }

    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        (subview as? PanelCellView)?.setHovered(hovered)
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    override func prepareForReuse() {
        super.prepareForReuse()
        hovered = false
        dropHighlight = nil
        isDragSource = false
    }

    override func drawBackground(in dirtyRect: NSRect) {
        if let highlight = dropHighlight {
            drawDropHighlight(color: highlight.color, band: highlight.band)
            return
        }
        guard hoverable, hovered else { return }
        NSColor.labelColor.withAlphaComponent(0.08).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 6, dy: 1), xRadius: 5, yRadius: 5).fill()
    }

    private func drawDropHighlight(color: NSColor, band: DropBand) {
        let radius: CGFloat = 7
        let inset = bounds.insetBy(dx: 6, dy: 0)
        // 표의 행은 위쪽 원점이다. 이어지는 쪽은 둥근 모서리를 행 밖으로 밀어내 잘리게 한다.
        let rect: NSRect
        switch band {
        case .single: rect = inset.insetBy(dx: 0, dy: 1)
        case .top: rect = NSRect(x: inset.minX, y: inset.minY + 1, width: inset.width, height: inset.height - 1 + radius)
        case .middle: rect = NSRect(x: inset.minX, y: inset.minY - radius, width: inset.width, height: inset.height + radius * 2)
        case .bottom: rect = NSRect(x: inset.minX, y: inset.minY - radius, width: inset.width, height: inset.height - 1 + radius)
        }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: bounds).addClip()
        color.withAlphaComponent(0.18).setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
        color.withAlphaComponent(0.9).setFill()
        NSRect(x: inset.minX, y: max(rect.minY, bounds.minY), width: 3, height: min(rect.maxY, bounds.maxY) - max(rect.minY, bounds.minY)).fill() // 왼쪽 강조 막대
        NSGraphicsContext.restoreGraphicsState()
    }
}

final class PanelCellView: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("PanelCell")

    private let label = NSTextField(labelWithString: "")
    private let trailing = NSTextField(labelWithString: "")
    private let highlight = GradientView()
    private let closeButton = FirstMouseButton()
    private let iconView = NSImageView()
    private let dot = NSView() // 프로필 색 점
    private let bar = NSView() // 프로필 구간을 따라 이어지는 색 띠
    private var leading: NSLayoutConstraint!
    private var labelTrailing: NSLayoutConstraint!
    private var closable = false
    private var baseTrailing = "" // 놓기 안내를 지운 뒤 되돌릴 원래 글자
    var onClose: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        highlight.cornerRadius = 5
        closeButton.isBordered = false
        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "탭 닫기")?.withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
        closeButton.imagePosition = .imageOnly
        closeButton.contentTintColor = .secondaryLabelColor
        closeButton.toolTip = "탭 닫기"
        closeButton.target = self
        closeButton.action = #selector(closeClicked)
        closeButton.isHidden = true
        iconView.imageScaling = .scaleProportionallyUpOrDown
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 4
        bar.wantsLayer = true
        for view in [highlight, bar, dot, iconView, label, trailing, closeButton] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        trailing.setContentHuggingPriority(.required, for: .horizontal)
        trailing.setContentCompressionResistancePriority(.required, for: .horizontal)
        trailing.font = .systemFont(ofSize: 11)
        trailing.textColor = .secondaryLabelColor
        leading = label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12)
        labelTrailing = label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -12)
        NSLayoutConstraint.activate([
            leading,
            labelTrailing,
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            dot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            dot.centerYAnchor.constraint(equalTo: centerYAnchor),
            dot.widthAnchor.constraint(equalToConstant: 8),
            dot.heightAnchor.constraint(equalToConstant: 8),
            bar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
            bar.widthAnchor.constraint(equalToConstant: 2),
            bar.topAnchor.constraint(equalTo: topAnchor),
            bar.bottomAnchor.constraint(equalTo: bottomAnchor),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            closeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 18),
            closeButton.heightAnchor.constraint(equalToConstant: 18),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            trailing.leadingAnchor.constraint(greaterThanOrEqualTo: label.trailingAnchor, constant: 6),
            trailing.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            trailing.centerYAnchor.constraint(equalTo: centerYAnchor),
            highlight.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 13),
            highlight.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            highlight.topAnchor.constraint(equalTo: topAnchor, constant: 1),
            highlight.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setHovered(_ hovered: Bool) {
        let showsClose = hovered && closable
        closeButton.isHidden = !showsClose
        labelTrailing.constant = showsClose ? -30 : -12
    }

    @objc private func closeClicked() { onClose?() }

    /// 끄는 동안 놓을 프로필 이름 줄의 오른쪽 글자를 "여기로 이동/복사" 로 바꾼다. nil 이면 원래대로.
    func setDropHint(_ text: String?) {
        if let text {
            trailing.stringValue = text
            trailing.textColor = .labelColor
            trailing.font = .systemFont(ofSize: 11, weight: .semibold)
        } else {
            trailing.stringValue = baseTrailing
            trailing.textColor = .secondaryLabelColor
            trailing.font = .systemFont(ofSize: 11)
        }
    }

    func configure(_ row: PanelRow, icon: NSImage? = nil, tint: NSColor? = nil) {
        dot.isHidden = true
        bar.isHidden = true
        iconView.image = icon
        iconView.isHidden = icon == nil
        if case .tab = row { closable = true } else { closable = false }
        onClose = nil
        setHovered(false)
        highlight.setGradient(from: nil, to: nil)
        label.maximumNumberOfLines = 1
        label.alphaValue = 1
        trailing.stringValue = ""
        toolTip = nil
        switch row {
        case .notice(let kind, let text):
            leading.constant = 12
            label.stringValue = text
            label.font = .systemFont(ofSize: 11)
            label.textColor = kind == .realign ? .secondaryLabelColor : .systemOrange
            label.maximumNumberOfLines = 3
            label.lineBreakMode = .byWordWrapping
        case .profile(_, _, let name, let tabCount, let collapsed, let running):
            leading.constant = tint == nil ? 12 : 26
            dot.isHidden = tint == nil
            dot.layer?.backgroundColor = tint?.withAlphaComponent(running ? 0.8 : 0.35).cgColor
            label.stringValue = (running ? (collapsed ? "▸ " : "▾ ") : "") + name
            label.font = .systemFont(ofSize: 12, weight: .semibold)
            label.textColor = running ? .labelColor : .secondaryLabelColor
            label.lineBreakMode = .byTruncatingTail
            trailing.stringValue = running ? "\(tabCount)" : "열기"
        case .incognito(let windowIDs, let tabCount):
            leading.constant = 12
            label.stringValue = "시크릿 창 \(windowIDs.count)개 · 탭 \(tabCount)개"
            label.font = .systemFont(ofSize: 12, weight: .medium)
            label.textColor = .secondaryLabelColor
            label.lineBreakMode = .byTruncatingTail
            trailing.stringValue = "보기"
        case .window(let ordinal, let tabCount, let minimized):
            leading.constant = 22
            bar.isHidden = tint == nil
            bar.layer?.backgroundColor = tint?.withAlphaComponent(0.3).cgColor
            label.stringValue = "창 \(ordinal) · 탭 \(tabCount)개" + (minimized ? " · 최소화" : "")
            label.font = .systemFont(ofSize: 10, weight: .medium)
            label.textColor = .tertiaryLabelColor
            label.lineBreakMode = .byTruncatingTail
        case .tab(_, _, let title, let isActive, let isFront, let minimized):
            leading.constant = icon == nil ? 22 : 42
            bar.isHidden = tint == nil
            bar.layer?.backgroundColor = tint?.withAlphaComponent(0.3).cgColor
            iconView.alphaValue = minimized ? 0.5 : 1
            label.stringValue = title
            label.font = .systemFont(ofSize: 12, weight: isActive ? .medium : .regular)
            label.textColor = .labelColor
            label.alphaValue = minimized ? 0.5 : 1
            label.lineBreakMode = .byTruncatingTail
            toolTip = title
            if isFront {
                let color = tint ?? .controlAccentColor
                highlight.setGradient(from: color.withAlphaComponent(0.22), to: color.withAlphaComponent(0.04))
            } else if isActive {
                highlight.setGradient(from: NSColor.labelColor.withAlphaComponent(0.07), to: nil)
            }
        }
        baseTrailing = trailing.stringValue
        trailing.textColor = .secondaryLabelColor
        trailing.font = .systemFont(ofSize: 11)
    }
}
