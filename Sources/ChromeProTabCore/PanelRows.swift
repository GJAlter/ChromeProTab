import Foundation

public enum NoticeKind: Equatable, Sendable {
    case accessibility
    case automation
    case realign
    case info
}

public enum PanelRow: Equatable, Sendable {
    case notice(kind: NoticeKind, text: String)
    case profile(key: String, id: String?, name: String, tabCount: Int, collapsed: Bool, running: Bool)
    case window(ordinal: Int, tabCount: Int, minimized: Bool)
    case tab(windowID: String, tabID: String, title: String, isActive: Bool, isFront: Bool, minimized: Bool)
    case incognito(windowIDs: [String], tabCount: Int)
}

public enum PanelRows {
    public static let unknownProfileKey = "?"
    public static let maxTitleLength = 512

    /// query 가 있으면 제목이나 URL 에 모든 단어가 들어 있는 탭만 남기고, 접힌 프로필도 펼쳐서 보여 준다.
    public static func build(windows: [ChromeWindow], profileIDByWindow: [String: String], profiles: [ChromeProfile], collapsed: Set<String>, hidden: Set<String> = [], query: String = "", incognito: [IncognitoWindow] = []) -> [PanelRow] {
        let frontWindowID = windows.filter { !$0.minimized }.min { $0.zIndex < $1.zIndex }?.id
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        let searching = !terms.isEmpty
        // Chrome 은 맨 앞 창부터 돌려주므로 그대로 쓰면 포커스가 바뀔 때마다 순서가 뒤집힌다. 창 ID 는 열린 순서대로 커진다.
        let windows = windows.sorted { openedEarlier($0.id, $1.id) }
        let incognito = incognito.sorted { openedEarlier($0.id, $1.id) }
        var rows: [PanelRow] = []

        func matches(_ tab: ChromeTab) -> Bool {
            terms.allSatisfy { term in [tab.title, tab.url].contains { $0.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) != nil } }
        }

        func append(key: String, id: String?, name: String, windows group: [ChromeWindow]) {
            let shown = group.map { window in (window: window, tabs: Array(window.tabs.enumerated()).filter { !searching || matches($0.element) }) }
            let tabCount = shown.reduce(0) { $0 + $1.tabs.count }
            if searching && tabCount == 0 { return }
            let isCollapsed = !searching && collapsed.contains(key)
            rows.append(.profile(key: key, id: id, name: name, tabCount: tabCount, collapsed: isCollapsed, running: !group.isEmpty))
            guard !isCollapsed else { return }
            for (offset, entry) in shown.enumerated() where !entry.tabs.isEmpty {
                if group.count > 1 { rows.append(.window(ordinal: offset + 1, tabCount: entry.tabs.count, minimized: entry.window.minimized)) }
                for (index, tab) in entry.tabs {
                    let isActive = index == entry.window.activeTabIndex - 1
                    rows.append(.tab(windowID: entry.window.id, tabID: tab.id, title: displayTitle(tab), isActive: isActive, isFront: isActive && entry.window.id == frontWindowID, minimized: entry.window.minimized))
                }
            }
        }

        let known = Set(profiles.map(\.id))
        for profile in profiles where !hidden.contains(profile.id) {
            append(key: profile.id, id: profile.id, name: profile.name, windows: windows.filter { profileIDByWindow[$0.id] == profile.id })
        }
        let unknown = windows.filter { profileIDByWindow[$0.id].map { !known.contains($0) } ?? true }
        if !unknown.isEmpty { append(key: unknownProfileKey, id: nil, name: "프로필 미상", windows: unknown) }
        if searching && rows.isEmpty { rows.append(.notice(kind: .info, text: "일치하는 탭이 없습니다.")) }
        if !searching && !incognito.isEmpty { rows.append(.incognito(windowIDs: incognito.map(\.id), tabCount: incognito.reduce(0) { $0 + $1.tabCount })) }
        return rows
    }

    private static func openedEarlier(_ a: String, _ b: String) -> Bool {
        if let x = Int(a), let y = Int(b) { return x < y }
        return a < b
    }

    static func displayTitle(_ tab: ChromeTab) -> String {
        let text = tab.title.isEmpty ? (tab.url.isEmpty ? "(제목 없음)" : tab.url) : tab.title
        let singleLine = text.replacingOccurrences(of: "\n", with: " ")
        return singleLine.count > maxTitleLength ? String(singleLine.prefix(maxTitleLength)) : singleLine
    }
}
