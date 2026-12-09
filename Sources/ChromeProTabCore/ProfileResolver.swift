import Foundation

public enum AXTitle {
    public static let marker = " - Chrome - "

    /// "<탭 제목>[ - <상태>] - Chrome - <표시 이름>" 을 나눈다.
    public static func split(_ title: String) -> (tabTitle: String, displayName: String?) {
        guard let range = title.range(of: marker, options: .backwards) else { return (title, nil) }
        return (String(title[..<range.lowerBound]), String(title[range.upperBound...]))
    }
}

/// 창의 프로필은 바뀌지 않으므로 한 번 확정한 대응을 창이 사라질 때까지 유지한다.
public struct ProfileResolver {
    private var cache: [String: String] = [:] // 창 ID → 프로필 ID

    public init() {}

    public var profileIDByWindow: [String: String] { cache }

    public func hasUnresolved(_ windows: [ChromeWindow]) -> Bool { windows.contains { cache[$0.id] == nil } }

    /// 앱을 다시 켰을 때 이전에 확정한 대응을 되살린다.
    public mutating func seed(_ mapping: [String: String]) {
        cache.merge(mapping) { current, _ in current }
    }

    public mutating func prune(keeping windows: [ChromeWindow]) {
        let ids = Set(windows.map(\.id))
        cache = cache.filter { ids.contains($0.key) }
    }

    public mutating func prune(keepingProfiles ids: Set<String>) {
        cache = cache.filter { ids.contains($0.value) }
    }

    /// 제목·주소·위치가 모두 같아 가릴 수 없는 창을 위한 방법. 호출자가 창마다 서로 다른 프레임으로 잠깐 옮긴 뒤 읽은 AX 창 목록을 넘기면, 그 프레임에 있는 AX 창이 하나뿐일 때 그 창의 프로필로 확정한다.
    public mutating func assign(shiftedFrames: [String: WindowFrame], axWindows: [AXWindowInfo], profiles: [ChromeProfile]) {
        for (windowID, frame) in shiftedFrames where cache[windowID] == nil {
            let matches = axWindows.filter { $0.frame == frame }
            guard matches.count == 1, let name = AXTitle.split(matches[0].title).displayName else { continue }
            let owners = profiles.filter { $0.expectedDisplayNames.contains(name) }
            if owners.count == 1 { cache[windowID] = owners[0].id }
        }
    }

    public mutating func resolve(windows: [ChromeWindow], axWindows: [AXWindowInfo], profiles: [ChromeProfile]) {
        let candidates = axWindows.map { ax -> (info: AXWindowInfo, tabTitle: String, profileDir: String?) in
            let (tabTitle, displayName) = AXTitle.split(ax.title)
            let matched = displayName.map { name in profiles.filter { $0.expectedDisplayNames.contains(name) } } ?? []
            return (ax, tabTitle, matched.count == 1 ? matched[0].id : nil)
        }
        // 창마다 가장 잘 맞는 AX 창들을 구한다. 이미 확정된 창도 같은 AX 창을 두고 경쟁하므로 함께 계산한다.
        let best: [(window: ChromeWindow, candidates: Set<Int>)] = windows.map { window in
            guard let active = window.activeTab else { return (window, []) }
            var bestScore = 0
            var indexes: Set<Int> = []
            for (index, candidate) in candidates.enumerated() {
                let titleMatches = !active.title.isEmpty && (candidate.tabTitle == active.title || candidate.tabTitle.hasPrefix(active.title + " - "))
                let urlMatches = candidate.info.documentURL != nil && candidate.info.documentURL == active.url
                guard titleMatches || urlMatches else { continue }
                let score = (titleMatches ? 1 : 0) + (urlMatches ? 1 : 0) + (candidate.info.frame == window.frame ? 1 : 0)
                if score > bestScore {
                    bestScore = score
                    indexes = [index]
                } else if score == bestScore {
                    indexes.insert(index)
                }
            }
            return (window, indexes)
        }
        for entry in best where cache[entry.window.id] == nil && !entry.candidates.isEmpty {
            // 후보가 여럿이어도 모두 같은 프로필이면 확정한다.
            let owners = Set(entry.candidates.map { candidates[$0].profileDir })
            guard owners.count == 1, let dir = owners.first ?? nil else { continue }
            // 같은 AX 창들을 두고 경쟁하는 창이 AX 창보다 많으면 AX 목록이 덜 읽힌 것이다. 이때 확정하면 다른 프로필의 창을 잘못 붙이게 된다.
            guard best.filter({ $0.candidates == entry.candidates }).count <= entry.candidates.count else { continue }
            cache[entry.window.id] = dir
        }
    }
}
