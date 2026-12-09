import Foundation

/// 패널에서 프로필을 구분하기 위한 이름과 색 배정.
public enum ProfileStyle {
    /// Chrome 표기가 "<계정 이름> (<프로필 이름>)" 이면 괄호 안의 이름을 쓴다.
    public static func shortName(_ displayName: String) -> String {
        guard displayName.hasSuffix(")"), let open = displayName.range(of: " (", options: .backwards) else { return displayName }
        let inner = displayName[open.upperBound..<displayName.index(before: displayName.endIndex)]
        return inner.isEmpty ? displayName : String(inner)
    }

    /// 프로필 ID → 패널에 보일 이름. 별칭이 우선이고, 줄인 이름이 서로 겹치면 줄이지 않는다.
    public static func displayNames(profileIDs: [String], aliases: [String: String]) -> [String: String] {
        let short = profileIDs.filter { aliases[$0] == nil }.map(shortName)
        let duplicated = Set(short.filter { name in short.filter { $0 == name }.count > 1 })
        return Dictionary(uniqueKeysWithValues: profileIDs.map { id in
            if let alias = aliases[id] { return (id, alias) }
            let name = shortName(id)
            return (id, duplicated.contains(name) ? id : name)
        })
    }

    /// 아직 색이 없는 프로필에 다른 프로필이 쓰지 않는 색 번호를 준다. 이미 정해진 색은 바꾸지 않는다.
    public static func assignColors(profileIDs: [String], existing: [String: Int], paletteCount: Int) -> [String: Int] {
        var result = existing
        for id in profileIDs where result[id] == nil {
            let used = Set(result.values)
            result[id] = (0..<paletteCount).first { !used.contains($0) } ?? (result.count % max(paletteCount, 1))
        }
        return result
    }

    /// 행마다 그 행이 속한 프로필의 키. 프로필 행보다 앞에 있는 안내 줄은 빈 문자열이다.
    public static func profileKeys(for rows: [PanelRow]) -> [String] {
        var current = ""
        return rows.map { row in
            switch row {
            case .profile(let key, _, _, _, _, _):
                current = key
                return key
            case .notice, .incognito: return ""
            case .window, .tab: return current
            }
        }
    }
}
