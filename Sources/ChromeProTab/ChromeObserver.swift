import AppKit
import ApplicationServices

/// Chrome 의 창 이벤트(제목 변경, 창 생성, 포커스 창 변경 등)를 받아 즉시 갱신을 요청한다.
/// 백그라운드 탭의 변화는 창 제목에 드러나지 않으므로 주기 폴링과 함께 쓴다.
final class ChromeObserver {
    var onChange: (() -> Void)? // 메인 스레드에서 호출
    var onWindowCreated: (() -> Void)? // 메인 스레드에서 지연 없이 호출
    var onDeactivated: (() -> Void)? // Chrome 이 맨 앞 앱에서 물러날 때 지연 없이 호출

    private static let notifications = [
        kAXTitleChangedNotification, kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification,
        kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification, kAXWindowMovedNotification, kAXWindowResizedNotification, kAXApplicationDeactivatedNotification,
    ]
    private static let minimumInterval: TimeInterval = 0.25 // 제목이 계속 바뀌는 페이지가 갱신을 몰아치지 않게 한다
    private static let settleDelay: TimeInterval = 0.05

    private var observer: AXObserver?
    private var observedPID: pid_t = 0
    private var scheduled = false
    private var lastFired = Date.distantPast

    init() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(applicationsChanged), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(applicationsChanged), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
    }

    /// 권한이 아직 없거나 Chrome 이 막 떠서 붙지 못했을 수 있으므로 주기적으로 다시 불러도 된다.
    func attachIfNeeded() {
        guard AXIsProcessTrusted(), let chrome = NSRunningApplication.runningApplications(withBundleIdentifier: ChromeEvents.bundleIdentifier).first else {
            detach()
            return
        }
        let pid = chrome.processIdentifier
        if observer != nil, observedPID == pid { return }
        detach()

        var created: AXObserver?
        let callback: AXObserverCallback = { _, _, notification, context in
            guard let context else { return }
            let observer = Unmanaged<ChromeObserver>.fromOpaque(context).takeUnretainedValue()
            Trace.log("ax \(notification)")
            if notification as String == kAXWindowCreatedNotification { observer.onWindowCreated?() }
            if notification as String == kAXApplicationDeactivatedNotification {
                observer.onDeactivated?()
                return
            }
            observer.notified()
        }
        guard AXObserverCreate(pid, callback, &created) == .success, let created else { return }
        let app = AXUIElementCreateApplication(pid)
        let context = Unmanaged.passUnretained(self).toOpaque()
        let added = Self.notifications.filter { AXObserverAddNotification(created, app, $0 as CFString, context) == .success }
        guard !added.isEmpty else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        observer = created
        observedPID = pid
    }

    private func detach() {
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        observer = nil
        observedPID = 0
    }

    @objc private func applicationsChanged(_ notification: Notification) {
        guard (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == ChromeEvents.bundleIdentifier else { return }
        if notification.name == NSWorkspace.didTerminateApplicationNotification { detach() } else { attachIfNeeded() }
        onChange?()
    }

    private func notified() {
        guard !scheduled else { return }
        scheduled = true
        let delay = max(Self.settleDelay, Self.minimumInterval - Date().timeIntervalSince(lastFired))
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            self.scheduled = false
            self.lastFired = Date()
            self.onChange?()
        }
    }
}
