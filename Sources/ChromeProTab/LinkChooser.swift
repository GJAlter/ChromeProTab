import AppKit

/// 링크를 어느 프로필로 열지 고르는 작은 창. 마우스 근처에 뜨고, 숫자 키로 고르며 Esc 로 취소한다.
final class LinkChooser: NSObject, NSWindowDelegate {
    struct Choice {
        let profileID: String
        let remember: Bool
    }

    private let panel: ChooserPanel
    private let profiles: [LinkOpener.ProfileStyleInfo]
    private let onFinish: (Choice?) -> Void
    private let rememberBox = NSButton(checkboxWithTitle: "이 사이트는 항상 이 프로필로", target: nil, action: nil)
    private var finished = false
    private var becameKey = false
    private var previousApp: NSRunningApplication?
    static private(set) var isShowing = false // 선택 창 때문에 앱이 앞에 와도 탭 패널을 띄우지 않으려고 둔다

    init(url: URL, profiles: [LinkOpener.ProfileStyleInfo], onFinish: @escaping (Choice?) -> Void) {
        self.profiles = profiles
        self.onFinish = onFinish
        panel = ChooserPanel(contentRect: NSRect(x: 0, y: 0, width: 280, height: 100), styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .auxiliary]
        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.delegate = self
        panel.onKey = { [weak self] in self?.handleKey($0) ?? false }
        build(host: url.host ?? "")
    }

    private func build(host: String) {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 30, left: 14, bottom: 14, right: 14)

        let title = NSTextField(labelWithString: "어느 프로필로 열까요?")
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        let subtitle = NSTextField(labelWithString: host)
        subtitle.font = .systemFont(ofSize: 11)
        subtitle.textColor = .secondaryLabelColor
        subtitle.lineBreakMode = .byTruncatingMiddle
        stack.addArrangedSubview(title)
        stack.addArrangedSubview(subtitle)
        stack.setCustomSpacing(10, after: subtitle)

        for (index, profile) in profiles.enumerated() {
            let button = NSButton(title: "", target: self, action: #selector(pick(_:)))
            button.tag = index
            button.bezelStyle = .regularSquare
            button.isBordered = true
            button.attributedTitle = label(for: profile, number: index + 1)
            button.alignment = .left
            button.translatesAutoresizingMaskIntoConstraints = false
            button.widthAnchor.constraint(equalToConstant: 252).isActive = true
            button.heightAnchor.constraint(equalToConstant: 28).isActive = true
            stack.addArrangedSubview(button)
        }
        stack.setCustomSpacing(10, after: stack.arrangedSubviews.last!)
        rememberBox.font = .systemFont(ofSize: 12)
        stack.addArrangedSubview(rememberBox)

        panel.contentView = stack
        stack.layoutSubtreeIfNeeded()
        panel.setContentSize(NSSize(width: 280, height: stack.fittingSize.height))
    }

    private func label(for profile: LinkOpener.ProfileStyleInfo, number: Int) -> NSAttributedString {
        let text = NSMutableAttributedString(string: "  ● ", attributes: [.foregroundColor: profile.color, .font: NSFont.systemFont(ofSize: 13)])
        text.append(NSAttributedString(string: profile.name, attributes: [.foregroundColor: NSColor.labelColor, .font: NSFont.systemFont(ofSize: 13)]))
        if number <= 9 { text.append(NSAttributedString(string: "   \(number)", attributes: [.foregroundColor: NSColor.tertiaryLabelColor, .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)])) }
        return text
    }

    func show() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        var origin = NSPoint(x: mouse.x - panel.frame.width / 2, y: mouse.y - panel.frame.height - 8)
        if let visible = screen?.visibleFrame {
            origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - panel.frame.width - 8)
            origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - panel.frame.height - 8)
        }
        panel.setFrameOrigin(origin)
        // 숫자 키·Esc 를 받으려면 앱이 앞에 있어야 한다. 취소하면 원래 앱으로 돌려준다.
        previousApp = NSWorkspace.shared.frontmostApplication
        Self.isShowing = true
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func close() { finish(nil) }

    @objc private func pick(_ sender: NSButton) {
        guard profiles.indices.contains(sender.tag) else { return }
        finish(Choice(profileID: profiles[sender.tag].id, remember: rememberBox.state == .on))
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        if event.keyCode == 53 { // Esc
            finish(nil)
            return true
        }
        if let digit = event.charactersIgnoringModifiers.flatMap(Int.init), profiles.indices.contains(digit - 1) {
            finish(Choice(profileID: profiles[digit - 1].id, remember: rememberBox.state == .on))
            return true
        }
        return false
    }

    func windowDidBecomeKey(_ notification: Notification) { becameKey = true }

    /// 다른 곳을 누르면 취소로 본다. 아직 앞에 오기 전의 신호는 무시한다.
    func windowDidResignKey(_ notification: Notification) {
        if becameKey { finish(nil) }
    }

    private func finish(_ choice: Choice?) {
        guard !finished else { return }
        finished = true
        Self.isShowing = false
        panel.orderOut(nil)
        if choice == nil, let previousApp, previousApp.bundleIdentifier != Bundle.main.bundleIdentifier { previousApp.activate() }
        onFinish(choice)
    }
}

private final class ChooserPanel: NSPanel {
    var onKey: ((NSEvent) -> Bool)?
    override var canBecomeKey: Bool { true }
    override func keyDown(with event: NSEvent) {
        if onKey?(event) != true { super.keyDown(with: event) }
    }
    override func cancelOperation(_ sender: Any?) { _ = onKey?(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!) }
}
