import Foundation

/// Chrome 의 Local State 해석. macOS 가 다른 앱의 접근을 막아서 앱은 쓰지 않는다(프로필 메뉴를 쓴다). 확장 경로에서 gaia id 대응에 쓸 수 있어 남겨 둔다.
public enum LocalState {
    public static let path = "Library/Application Support/Google/Chrome/Local State"

    public static func profiles(from data: Data) -> [ChromeProfile] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cache = (root["profile"] as? [String: Any])?["info_cache"] as? [String: [String: Any]] else { return [] }
        return cache.map { dir, info in
            let name = info["name"] as? String ?? dir
            let usesDefaultName = (info["is_using_default_name"] as? NSNumber)?.boolValue ?? false
            let gaiaNames = [info["gaia_given_name"], info["gaia_name"]].compactMap { $0 as? String }
            return ChromeProfile(id: dir, name: name, expectedDisplayNames: expectedDisplayNames(localName: name, gaiaNames: gaiaNames, usesDefaultName: usesDefaultName))
        }.sorted { sortKey($0.id) < sortKey($1.id) }
    }

    /// Chrome 은 계정 이름과 프로필 이름이 같으면 하나만, 다르면 "<계정 이름> (<프로필 이름>)" 을 쓴다.
    /// 이름이 겹칠 때 전체 이름을 쓸 수 있어 계정 이름 후보를 모두 받는다.
    public static func expectedDisplayNames(localName: String, gaiaNames: [String], usesDefaultName: Bool) -> Set<String> {
        let gaia = gaiaNames.filter { !$0.isEmpty }
        if gaia.isEmpty { return [localName] }
        return Set(gaia.map { usesDefaultName || $0.caseInsensitiveCompare(localName) == .orderedSame ? $0 : "\($0) (\(localName))" })
    }

    private static func sortKey(_ dir: String) -> (Int, Int, String) {
        if dir == "Default" { return (0, 0, dir) }
        if dir.hasPrefix("Profile "), let n = Int(dir.dropFirst("Profile ".count)) { return (1, n, dir) }
        return (2, 0, dir)
    }
}
