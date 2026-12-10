import Foundation

/// 패널에서 탭을 끌어 다른 프로필로 옮길 때, 놓은 위치가 어느 프로필인지 정한다.
public enum PanelDrop {
    public struct Target: Equatable, Sendable {
        public let headerRow: Int // 강조할 프로필 이름 줄
        public let profileID: String
    }

    /// 끌 수 있는 탭인지. http/https 주소만 다른 프로필에서 다시 열 수 있다.
    public static func isMovable(url: String) -> Bool {
        guard let scheme = URLComponents(string: url)?.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }

    /// row 는 표가 제안한 위치(0...rows.count), above 는 줄 사이에 놓는 경우.
    /// 줄 사이에 놓으면 아래 줄의 구역으로 보되, 아래 줄이 프로필 이름이면(구역 경계) 위 구역으로 본다.
    public static func target(rows: [PanelRow], proposedRow row: Int, above: Bool, sourceProfileID: String?) -> Target? {
        guard !rows.isEmpty else { return nil }
        var index = min(max(row, 0), rows.count - 1)
        if above, row > 0, row >= rows.count || isProfileHeader(rows[row]) { index = row - 1 }
        guard let header = (0...index).reversed().first(where: { isProfileHeader(rows[$0]) }) else { return nil }
        // 프로필 구역 뒤에 오는 시크릿 줄·안내 줄은 어느 구역에도 속하지 않는다.
        if rows[(header + 1)..<(index + 1)].contains(where: { row in
            switch row {
            case .tab, .window: return false
            default: return true
            }
        }) { return nil }
        guard case .profile(_, let id?, _, _, _, _) = rows[header], id != sourceProfileID else { return nil }
        return Target(headerRow: header, profileID: id)
    }

    /// 프로필 이름 줄부터 그 아래로 이어지는 창·탭 줄까지. 끄는 동안 이 범위를 한 덩어리로 강조한다.
    public static func sectionRange(rows: [PanelRow], headerRow: Int) -> ClosedRange<Int>? {
        guard rows.indices.contains(headerRow), isProfileHeader(rows[headerRow]) else { return nil }
        var last = headerRow
        while last + 1 < rows.count {
            switch rows[last + 1] {
            case .tab, .window: last += 1
            default: return headerRow...last
            }
        }
        return headerRow...last
    }

    private static func isProfileHeader(_ row: PanelRow) -> Bool {
        if case .profile = row { return true }
        return false
    }
}
