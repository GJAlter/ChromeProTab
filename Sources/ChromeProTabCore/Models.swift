import Foundation

/// 주 디스플레이 좌상단을 원점으로 하는 전역 좌표.
public struct WindowFrame: Equatable, Hashable, Sendable {
    public let left: Int
    public let top: Int
    public let right: Int
    public let bottom: Int

    public init(left: Int, top: Int, right: Int, bottom: Int) {
        self.left = left
        self.top = top
        self.right = right
        self.bottom = bottom
    }

    public var centerX: Int { (left + right) / 2 }
    public var centerY: Int { (top + bottom) / 2 }
}

public struct ChromeTab: Equatable, Sendable {
    public let id: String
    public let title: String
    public let url: String

    public init(id: String, title: String, url: String) {
        self.id = id
        self.title = title
        self.url = url
    }
}

public struct ChromeWindow: Equatable, Sendable {
    public let id: String
    public let zIndex: Int // 작을수록 앞
    public let frame: WindowFrame
    public let minimized: Bool
    public let activeTabIndex: Int // 1부터
    public let tabs: [ChromeTab]

    public init(id: String, zIndex: Int, frame: WindowFrame, minimized: Bool, activeTabIndex: Int, tabs: [ChromeTab]) {
        self.id = id
        self.zIndex = zIndex
        self.frame = frame
        self.minimized = minimized
        self.activeTabIndex = activeTabIndex
        self.tabs = tabs
    }

    public var activeTab: ChromeTab? { tabs.indices.contains(activeTabIndex - 1) ? tabs[activeTabIndex - 1] : nil }
}

/// 시크릿 창은 개수만 센다. 탭의 제목과 주소는 보관하지 않는다.
public struct IncognitoWindow: Equatable, Sendable {
    public let id: String
    public let zIndex: Int
    public let minimized: Bool
    public let tabCount: Int

    public init(id: String, zIndex: Int, minimized: Bool, tabCount: Int) {
        self.id = id
        self.zIndex = zIndex
        self.minimized = minimized
        self.tabCount = tabCount
    }
}

public struct AXWindowInfo: Equatable, Sendable {
    public let title: String
    public let documentURL: String?
    public let frame: WindowFrame

    public init(title: String, documentURL: String?, frame: WindowFrame) {
        self.title = title
        self.documentURL = documentURL
        self.frame = frame
    }
}

public struct ChromeProfile: Equatable, Sendable {
    public let id: String // Chrome 프로필 메뉴의 표시 이름
    public let name: String
    public let expectedDisplayNames: Set<String> // Chrome 이 창 제목 끝에 붙이는 표기 후보

    public init(id: String, name: String, expectedDisplayNames: Set<String>) {
        self.id = id
        self.name = name
        self.expectedDisplayNames = expectedDisplayNames
    }
}
