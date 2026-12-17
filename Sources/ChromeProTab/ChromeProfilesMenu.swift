import AppKit
import ApplicationServices

/// Chrome 메뉴 막대의 "프로필" 메뉴. 항목 제목이 창 제목 끝에 붙는 표시 이름과 같아서 프로필 목록으로 쓴다.
/// Chrome 의 데이터 폴더(Local State)는 macOS 가 다른 앱의 접근을 막으므로 읽지 않는다.
enum ChromeProfilesMenu {
    private static let itemIdentifier = "switchToProfileFromMenu:"

    static func names() -> [String] {
        profileItems().compactMap { ChromeMenuBar.value($0, kAXTitleAttribute) as? String }.filter { !$0.isEmpty }
    }

    /// 닫힌 프로필을 연다. Chrome 자신의 메뉴 항목을 누르는 것이다.
    @discardableResult static func open(name: String) -> Bool {
        guard let item = profileItems().first(where: { ChromeMenuBar.value($0, kAXTitleAttribute) as? String == name }) else { return false }
        return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
    }

    /// 메뉴 이름은 언어마다 달라서, 첫 항목의 식별자로 프로필 메뉴를 찾는다.
    private static func profileItems() -> [AXUIElement] {
        func isProfile(_ item: AXUIElement) -> Bool { ChromeMenuBar.value(item, kAXIdentifierAttribute) as? String == itemIdentifier }
        return ChromeMenuBar.menus().first { $0.first.map(isProfile) ?? false }?.filter(isProfile) ?? []
    }
}
