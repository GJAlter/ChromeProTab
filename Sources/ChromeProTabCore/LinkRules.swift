import Foundation

/// 다른 앱에서 누른 링크를 어느 프로필로 열지 정하는 규칙과 설정.
public struct LinkRule: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id = UUID() // 설정 창에서 줄을 구분하는 용도
    public var pattern: String // 예: example.com, docs.example.com/team
    public var profileID: String

    public init(pattern: String, profileID: String) {
        self.pattern = pattern
        self.profileID = profileID
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        pattern = try container.decode(String.self, forKey: .pattern)
        profileID = try container.decode(String.self, forKey: .profileID)
    }
}

public enum LinkFallback: Codable, Equatable, Hashable, Sendable {
    case frontProfile // 맨 앞 Chrome 창의 프로필
    case ask // 매번 프로필 선택 창
    case profile(String)
}

public struct LinkSettings: Codable, Equatable, Sendable {
    public var rules: [LinkRule] = []
    public var fallback: LinkFallback = .frontProfile
    public var switchToExistingTab = true
    public var optionClickChooser = true
    public var knownProfiles: [String] = [] // 권한이 없을 때도 설정 창이 프로필을 보여 주도록 마지막으로 본 목록을 둔다

    public init() {}
}

public enum LinkDecision: Equatable, Sendable {
    case profile(String)
    case ask
    case passThrough // 정할 수 없으면 Chrome 에 그대로 넘긴다
}

public enum LinkRules {
    /// 패턴을 (호스트, 경로 앞부분) 으로 푼다. 스킴과 `*.` 는 떼고 소문자로 맞춘다. 쓸 수 없는 패턴이면 nil.
    public static func parse(_ pattern: String) -> (host: String, path: String)? {
        var text = pattern.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for prefix in ["https://", "http://"] where text.hasPrefix(prefix) { text.removeFirst(prefix.count) }
        if text.hasPrefix("*.") { text.removeFirst(2) }
        let slash = text.firstIndex(of: "/")
        var host = String(text[..<(slash ?? text.endIndex)])
        var path = slash.map { String(text[$0...]) } ?? ""
        if let at = host.lastIndex(of: "@") { host = String(host[host.index(after: at)...]) }
        if let colon = host.lastIndex(of: ":") { host = String(host[..<colon]) }
        while host.hasSuffix(".") { host.removeLast() }
        if path == "/" { path = "" }
        if let cut = path.firstIndex(where: { $0 == "?" || $0 == "#" }) { path = String(path[..<cut]) }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-_"))
        guard !host.isEmpty, !host.hasPrefix("."), host.unicodeScalars.allSatisfy(allowed.contains) else { return nil }
        return (host, path)
    }

    /// 가장 구체적인 규칙을 고른다: 경로가 긴 것, 그다음 호스트 라벨이 많은 것, 그다음 먼저 적힌 것.
    public static func match(_ url: URL, rules: [LinkRule]) -> LinkRule? {
        guard let host = url.host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) else { return nil }
        let path = url.path.lowercased()
        var best: (rule: LinkRule, score: (Int, Int))?
        for rule in rules {
            guard let parsed = parse(rule.pattern), host == parsed.host || host.hasSuffix("." + parsed.host) else { continue }
            if !parsed.path.isEmpty {
                let prefix = parsed.path.hasSuffix("/") ? String(parsed.path.dropLast()) : parsed.path
                guard path == prefix || path.hasPrefix(prefix + "/") else { continue }
            }
            let score = (parsed.path.count, parsed.host.split(separator: ".").count)
            if best == nil || score > best!.score { best = (rule, score) }
        }
        return best?.rule
    }

    public static func decide(_ url: URL, settings: LinkSettings, frontProfile: String?, knownProfiles: Set<String>) -> LinkDecision {
        if let rule = match(url, rules: settings.rules), knownProfiles.contains(rule.profileID) { return .profile(rule.profileID) }
        switch settings.fallback {
        case .frontProfile: return frontProfile.map(LinkDecision.profile) ?? .passThrough
        case .ask: return .ask
        case .profile(let id): return knownProfiles.contains(id) ? .profile(id) : (frontProfile.map(LinkDecision.profile) ?? .passThrough)
        }
    }

    /// 이미 열린 탭과 같은 주소인지 볼 때 쓴다. 스킴·호스트는 소문자로, `#` 뒤와 경로 끝의 `/` 는 뺀다.
    public static func normalized(_ string: String) -> String? {
        guard var components = URLComponents(string: string), let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        components.scheme = scheme
        components.host = components.host?.lowercased()
        components.fragment = nil
        if components.port == (scheme == "https" ? 443 : 80) { components.port = nil }
        if components.path.hasSuffix("/") { components.path.removeLast() }
        return components.string
    }

    /// 선택 창의 "이 사이트는 항상 이 프로필로" 가 만드는 패턴. www. 는 뗀다.
    public static func pattern(for url: URL) -> String? {
        guard var host = url.host?.lowercased(), !host.isEmpty else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return host
    }
}
