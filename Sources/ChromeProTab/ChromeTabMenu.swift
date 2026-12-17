import AppKit
import ApplicationServices

/// Chrome "탭" 메뉴의 "탭을 새 창으로 이동". 페이지를 다시 열지 않고 탭을 그대로 옮기므로 로그인·입력 내용이 유지된다.
enum ChromeTabMenu {
    // 다른 메뉴 항목과 식별자가 같아(commandDispatch:) 제목으로만 찾을 수 있다. Chrome 이 한국어·영어일 때만 된다.
    private static let moveToNewWindowTitles: Set<String> = ["탭을 새 창으로 이동", "Move Tab to New Window"]

    /// 맨 앞 창의 활성 탭을 새 창으로 옮긴다. 메뉴가 꺼져 있어도 누르기는 성공으로 돌아오므로, 결과는 새 창이 생겼는지로 봐야 한다.
    static func pressMoveToNewWindow() -> Bool {
        guard let item = ChromeMenuBar.menus().reversed().lazy.flatMap({ $0 }).first(where: { (ChromeMenuBar.value($0, kAXTitleAttribute) as? String).map(moveToNewWindowTitles.contains) ?? false }) else { return false }
        // Chrome 이 앞으로 온 직후에는 메뉴가 아직 꺼져 있을 수 있다.
        let deadline = Date().addingTimeInterval(1)
        while Date() < deadline, ChromeMenuBar.value(item, kAXEnabledAttribute) as? Bool != true { Thread.sleep(forTimeInterval: 0.05) }
        return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
    }
}

/// Chrome 메뉴 막대를 손쉬운 사용 API 로 읽는다.
enum ChromeMenuBar {
    /// 메뉴마다의 항목 목록.
    static func menus() -> [[AXUIElement]] {
        guard AXIsProcessTrusted(), let chrome = NSRunningApplication.runningApplications(withBundleIdentifier: ChromeEvents.bundleIdentifier).first else { return [] }
        let app = AXUIElementCreateApplication(chrome.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 1)
        guard let bar = value(app, kAXMenuBarAttribute) else { return [] }
        return children(bar as! AXUIElement).map { children($0).flatMap(children) }
    }

    static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var result: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success ? result : nil
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] { value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
}
