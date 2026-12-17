import AppKit
import ChromeProTabCore
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let enabledKey = "panelEnabled"
    private static let coloredIconKey = "menuBarIconColored"
    private static let pollInterval: TimeInterval = 3 // 창 이벤트로 잡히지 않는 백그라운드 탭 변화용

    private let alwaysVisible: Bool
    private let source = AppleEventTabSource()
    private let observer = ChromeObserver()
    private var controller: PanelController!
    private let linkStore = LinkSettingsStore()
    private var linkOpener: LinkOpener!
    private var settingsWindow: SettingsWindowController!
    private var pendingLinks: [(URL, Bool)] = [] // 앱이 링크로 켜졌을 때 준비 전에 받은 링크
    private var statusItem: NSStatusItem!
    private var timer: Timer?
    private var enabled: Bool {
        get { UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.enabledKey) }
    }

    init(alwaysVisible: Bool) {
        self.alwaysVisible = alwaysVisible
    }

    /// 링크로 앱이 켜지는 경우를 놓치지 않도록 여기서 처리기를 등록한다.
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleGetURL(_:withReply:)), forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    @objc private func handleGetURL(_ event: NSAppleEventDescriptor, withReply reply: NSAppleEventDescriptor) {
        guard let text = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue, let url = URL(string: text) else { return }
        receive(url)
    }

    /// Finder 에서 연 HTML 파일 등. 프로필 규칙은 주소에만 쓰므로 파일은 Chrome 에 넘긴다.
    func application(_ application: NSApplication, open urls: [URL]) {
        urls.forEach(receive)
    }

    private func receive(_ url: URL) {
        let optionHeld = NSEvent.modifierFlags.contains(.option)
        guard let linkOpener else {
            pendingLinks.append((url, optionHeld))
            return
        }
        linkOpener.handle(url, optionHeld: optionHeld)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller = PanelController(source: source)
        settingsWindow = SettingsWindowController(store: linkStore)
        controller.switchToExistingTab = { [weak self] in self?.linkStore.settings.switchToExistingTab ?? true }
        linkOpener = LinkOpener(source: source, store: linkStore) { [weak self] ids in self?.controller.profileStyles(for: ids) ?? [] }
        controller.onProfiles = { [weak self] ids in
            guard let self else { return }
            self.linkStore.updateKnownProfiles(ids)
            self.linkStore.displayNames = Dictionary(uniqueKeysWithValues: self.controller.profileStyles(for: ids).map { ($0.id, $0.name) })
        }
        if linkStore.displayNames.isEmpty, !linkStore.settings.knownProfiles.isEmpty {
            linkStore.displayNames = Dictionary(uniqueKeysWithValues: controller.profileStyles(for: linkStore.settings.knownProfiles).map { ($0.id, $0.name) })
        }
        pendingLinks.forEach { linkOpener.handle($0.0, optionHeld: $0.1) }
        if CommandLine.arguments.contains("--show-settings") { settingsWindow.show() } // 개발 확인용
        if CommandLine.arguments.contains("--show-chooser"), let url = URL(string: "https://www.example.com/") { linkOpener.showChooser(for: url) } // 개발 확인용
        pendingLinks = []
        observer.onChange = { [weak self] in
            guard let self, self.controller.panel.isVisible else { return }
            self.controller.refresh()
        }
        observer.onWindowCreated = { [weak self] in self?.controller.snapNewWindows() }
        observer.onDeactivated = { [weak self] in self?.chromeDeactivated() }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        updateStatusIcon()
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(visibilityInputsChanged), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(applicationDeactivated(_:)), name: NSWorkspace.didDeactivateApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(visibilityInputsChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(visibilityInputsChanged), name: NSApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(visibilityInputsChanged), name: NSApplication.didResignActiveNotification, object: nil)
        updateVisibility()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let toggle = NSMenuItem(title: "패널 사용", action: #selector(toggleEnabled), keyEquivalent: "")
        toggle.target = self
        toggle.state = enabled ? .on : .off
        menu.addItem(toggle)
        menu.addItem(.separator())
        let align = NSMenuItem(title: "Chrome 창을 패널 옆에 정렬", action: #selector(toggleAlignment), keyEquivalent: "")
        align.target = self
        align.state = controller.alignmentEnabled ? .on : .off
        menu.addItem(align)
        let reserve = NSMenuItem(title: "작은 창 자리 비워 두기", action: controller.alignmentEnabled ? #selector(toggleReserveMini) : nil, keyEquivalent: "")
        reserve.target = self
        reserve.state = controller.reservesMiniSpace ? .on : .off
        menu.addItem(reserve)
        let pullBack = NSMenuItem(title: "직접 옮긴 창도 다시 끌어오기", action: controller.alignmentEnabled ? #selector(togglePullBack) : nil, keyEquivalent: "")
        pullBack.target = self
        pullBack.state = controller.pullBack ? .on : .off
        menu.addItem(pullBack)
        let realign = NSMenuItem(title: "옮긴 창 지금 다시 정렬", action: controller.alignmentEnabled ? #selector(realign) : nil, keyEquivalent: "")
        realign.target = self
        menu.addItem(realign)
        menu.addItem(.separator())
        if !controller.hiddenProfiles.isEmpty {
            let hidden = NSMenuItem(title: "숨긴 프로필", action: nil, keyEquivalent: "")
            let submenu = NSMenu()
            for id in controller.hiddenProfiles.sorted() {
                let item = NSMenuItem(title: "‘\(id)’ 다시 표시", action: #selector(unhideProfile(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = id
                submenu.addItem(item)
            }
            hidden.submenu = submenu
            menu.addItem(hidden)
        }
        let settings = NSMenuItem(title: "설정…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        let coloredIcon = NSMenuItem(title: "메뉴바 아이콘에 색 표시", action: #selector(toggleColoredIcon), keyEquivalent: "")
        coloredIcon.target = self
        coloredIcon.state = showsIconColors ? .on : .off
        menu.addItem(coloredIcon)
        let login = NSMenuItem(title: "로그인 시 실행", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        let accessibility = NSMenuItem(title: AXWindows.isTrusted ? "손쉬운 사용 권한: 허용됨" : "손쉬운 사용 권한 요청…", action: AXWindows.isTrusted ? nil : #selector(requestAccessibility), keyEquivalent: "")
        accessibility.target = self
        menu.addItem(accessibility)
        let automation = NSMenuItem(title: "자동화 설정 열기…", action: #selector(openAutomation), keyEquivalent: "")
        automation.target = self
        menu.addItem(automation)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "ChromeProTab 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    @objc private func toggleEnabled() {
        enabled.toggle()
        updateVisibility()
    }

    @objc private func toggleAlignment() { controller.alignmentEnabled.toggle() }
    @objc private func toggleReserveMini() { controller.reservesMiniSpace.toggle() }
    @objc private func togglePullBack() { controller.pullBack.toggle() }
    @objc private func realign() { controller.realignDetached() }
    @objc private func unhideProfile(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        controller.setHidden(false, profileID: id)
    }

    private var showsIconColors: Bool {
        get { UserDefaults.standard.object(forKey: Self.coloredIconKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.coloredIconKey) }
    }

    private func updateStatusIcon() { statusItem.button?.image = MenuBarIcon.image(colored: showsIconColors) }

    @objc private func openSettings() { settingsWindow.show() }

    @objc private func toggleColoredIcon() {
        showsIconColors.toggle()
        updateStatusIcon()
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
        } catch {
            let alert = NSAlert()
            alert.messageText = "로그인 시 실행 설정을 바꾸지 못했습니다."
            alert.informativeText = error.localizedDescription
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    @objc private func requestAccessibility() { Permissions.requestAccessibility() }
    @objc private func openAutomation() { Permissions.openAutomationSettings() }
    /// 앱 전환 알림이 올 때는 새 앱의 창이 아직 앞으로 오지 않았거나 Space 전환이 끝나지 않았을 수 있어, 바로 한 번 보고 잠시 뒤에 몇 번 더 본다.
    @objc private func visibilityInputsChanged() {
        updateVisibility()
        for delay in [0.1, 0.3, 0.6, 1.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.updateVisibility() }
        }
    }

    /// Chrome 이 맨 앞 앱이거나, 패널이 있는 디스플레이에서 맨 위에 보이는 창이 Chrome 일 때 보인다.
    /// 다른 디스플레이의 앱이 포커스를 가져가도 패널은 남고, 같은 디스플레이에서 다른 앱 창이 앞에 오면 숨는다.
    private func updateVisibility() {
        let chromeIsFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == ChromeEvents.bundleIdentifier
        let shouldShow = enabled && (alwaysVisible || chromeIsFront || (NSApp.isActive && !LinkChooser.isShowing) || controller.isPresentingDialog || chromeIsTopmostOnPanelScreen())
        Trace.log("visibility front=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?") show=\(shouldShow)")
        if shouldShow { show() } else if controller.panel.isVisible { hide() }
    }

    /// Chrome 이 비활성화됐다는 신호가 오면 다음 앱의 활성화 알림을 기다리지 않고 바로 숨긴다.
    private func chromeDeactivated() {
        Trace.log("chrome deactivated")
        visibilityInputsChanged()
    }

    /// 화면에 보이는 창을 앞에서부터 훑어, 패널 쪽 디스플레이에서 처음 만나는 일반 창이 Chrome 의 것인지 본다. 창 제목은 읽지 않는다.
    private func chromeIsTopmostOnPanelScreen() -> Bool {
        guard let chrome = NSRunningApplication.runningApplications(withBundleIdentifier: ChromeEvents.bundleIdentifier).first, let screen = controller.panelScreenFrame(),
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        for window in windows {
            guard (window[kCGWindowLayer as String] as? Int) == 0, let pid = window[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID, (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let dictionary = window[kCGWindowBounds as String] as? NSDictionary, let bounds = CGRect(dictionaryRepresentation: dictionary), bounds.width >= 100, bounds.height >= 100,
                  screen.contains(CGPoint(x: bounds.midX, y: bounds.midY)) else { continue }
            Trace.log("topmost on panel screen pid=\(pid) chrome=\(pid == chrome.processIdentifier)")
            return pid == chrome.processIdentifier
        }
        return false
    }

    @objc private func applicationDeactivated(_ notification: Notification) {
        guard (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == ChromeEvents.bundleIdentifier else { return }
        chromeDeactivated()
    }

    private func show() {
        controller.present()
        observer.attachIfNeeded()
        controller.refresh()
        guard timer == nil else { return }
        let timer = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            self?.updateVisibility()
            self?.observer.attachIfNeeded()
            self?.controller.refresh()
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func hide() {
        controller.cancelPresent()
        controller.panel.orderOut(nil)
        Trace.log("panel hidden")
        timer?.invalidate()
        timer = nil
    }
}
