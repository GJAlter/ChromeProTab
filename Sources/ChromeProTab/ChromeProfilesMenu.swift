import AppKit
import ApplicationServices

/// Chrome 메뉴 막대의 "프로필" 메뉴. 항목 제목이 창 제목 끝에 붙는 표시 이름과 같아서 프로필 목록으로 쓴다.
/// Chrome 의 데이터 폴더(Local State)는 macOS 가 다른 앱의 접근을 막으므로 읽지 않는다.
enum ChromeProfilesMenu {
    private static let itemIdentifier = "switchToProfileFromMenu:"

    static func names() -> [String] {
        profileItems().compactMap { value($0, kAXTitleAttribute) as? String }.filter { !$0.isEmpty }
    }

    /// 닫힌 프로필을 연다. 이 앱이 손쉬운 사용 API 로 수행하는 유일한 동작이며, Chrome 자신의 메뉴 항목을 누르는 것이다.
    @discardableResult static func open(name: String) -> Bool {
        guard let item = profileItems().first(where: { value($0, kAXTitleAttribute) as? String == name }) else { return false }
        return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
    }

    private static func profileItems() -> [AXUIElement] {
        guard AXIsProcessTrusted(), let chrome = NSRunningApplication.runningApplications(withBundleIdentifier: ChromeEvents.bundleIdentifier).first else { return [] }
        let app = AXUIElementCreateApplication(chrome.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 1)
        guard let bar = value(app, kAXMenuBarAttribute) else { return [] }
        // 메뉴 이름은 언어마다 달라서, 첫 항목의 식별자로 프로필 메뉴를 찾는다. 뒤쪽 메뉴부터 본다.
        for menu in children(bar as! AXUIElement).reversed() {
            let items = children(menu).flatMap(children)
            guard let first = items.first, value(first, kAXIdentifierAttribute) as? String == itemIdentifier else { continue }
            return items.filter { value($0, kAXIdentifierAttribute) as? String == itemIdentifier }
        }
        return []
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] { value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] }

    private static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var result: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success ? result : nil
    }
}
