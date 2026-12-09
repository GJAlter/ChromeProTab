import AppKit
import ApplicationServices
import ChromeProTabCore

/// 손쉬운 사용 API 로 Chrome 창의 제목(프로필 표시 이름 포함)·URL·프레임을 읽는다. 읽기 전용이다.
/// 비공개 API 두 개는 이 파일에만 둔다. 없으면 공개 API 만으로 현재 Space 의 창만 읽는다.
/// 수집 큐에서만 호출한다(찾아 둔 요소 번호를 기억한다).
enum AXWindows {
    private typealias GetWindow = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private typealias CreateWithRemoteToken = @convention(c) (CFData) -> Unmanaged<AXUIElement>?

    private static let defaultHandle = UnsafeMutableRawPointer(bitPattern: -2)
    private static let getWindow = dlsym(defaultHandle, "_AXUIElementGetWindow").map { unsafeBitCast($0, to: GetWindow.self) }
    private static let createWithRemoteToken = dlsym(defaultHandle, "_AXUIElementCreateWithRemoteToken").map { unsafeBitCast($0, to: CreateWithRemoteToken.self) }

    // 요소 번호는 Chrome 을 쓰는 동안 계속 커진다(오래 켜 둔 Chrome 에서 창이 1500번대에 있는 것을 확인). 찾은 번호를 기억하고, 모자랄 때만 넓게 훑는다.
    private static let scanAhead: UInt64 = 4000
    private static let fullScanInterval: TimeInterval = 15
    private static var knownPID: pid_t = 0
    private static var knownElementIDs: Set<UInt64> = []
    private static var lastFullScan = Date.distantPast

    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// expected 는 Chrome 이 알려 준 창 개수. 그만큼 찾을 때까지만 탐색 범위를 넓힌다.
    static func chromeWindows(expected: Int) -> [AXWindowInfo] {
        guard isTrusted, let chrome = NSRunningApplication.runningApplications(withBundleIdentifier: ChromeEvents.bundleIdentifier).first else { return [] }
        let pid = chrome.processIdentifier
        if pid != knownPID {
            knownPID = pid
            knownElementIDs = []
            lastFullScan = .distantPast
        }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)

        var elements = (value(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []
        var seen = Set(elements.compactMap(windowNumber))
        // AXWindows 는 현재 Space 의 창만 준다. 다른 Space 의 창은 요소 번호로 찾는다.
        guard createWithRemoteToken != nil, getWindow != nil else { return elements.compactMap(info) }

        func probe(_ ids: some Sequence<UInt64>) {
            for elementID in ids {
                guard let element = window(pid: pid, elementID: elementID) else {
                    knownElementIDs.remove(elementID)
                    continue
                }
                knownElementIDs.insert(elementID)
                if let number = windowNumber(element), seen.insert(number).inserted { elements.append(element) }
            }
        }

        probe(Array(knownElementIDs))
        if seen.count < expected {
            // 새 창은 대개 지금까지 본 번호보다 뒤에 있다.
            let top = knownElementIDs.max().map { $0 + 1 } ?? 0
            probe(top..<(top + scanAhead))
        }
        if seen.count < expected, Date().timeIntervalSince(lastFullScan) >= fullScanInterval {
            lastFullScan = Date()
            let top = (knownElementIDs.max() ?? 0) + scanAhead
            probe((0..<top).lazy.filter { !knownElementIDs.contains($0) })
        }
        return elements.compactMap(info)
    }

    private static func window(pid: pid_t, elementID: UInt64) -> AXUIElement? {
        var token = Data()
        withUnsafeBytes(of: pid) { token.append(contentsOf: $0) }
        withUnsafeBytes(of: Int32(0)) { token.append(contentsOf: $0) }
        withUnsafeBytes(of: Int32(0x636f_636f)) { token.append(contentsOf: $0) }
        withUnsafeBytes(of: elementID) { token.append(contentsOf: $0) }
        guard let element = createWithRemoteToken?(token as CFData)?.takeRetainedValue(), value(element, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole else { return nil }
        return element
    }

    private static func info(_ element: AXUIElement) -> AXWindowInfo? {
        guard let title = value(element, kAXTitleAttribute) as? String, let position = value(element, kAXPositionAttribute), let size = value(element, kAXSizeAttribute) else { return nil }
        var point = CGPoint.zero, extent = CGSize.zero
        AXValueGetValue(position as! AXValue, .cgPoint, &point)
        AXValueGetValue(size as! AXValue, .cgSize, &extent)
        let frame = WindowFrame(left: Int(point.x), top: Int(point.y), right: Int(point.x + extent.width), bottom: Int(point.y + extent.height))
        return AXWindowInfo(title: title, documentURL: value(element, kAXDocumentAttribute) as? String, frame: frame)
    }

    private static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var result: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success ? result : nil
    }

    private static func windowNumber(_ element: AXUIElement) -> CGWindowID? {
        guard let getWindow else { return nil }
        var number: CGWindowID = 0
        return getWindow(element, &number) == .success ? number : nil
    }
}
