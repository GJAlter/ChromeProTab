import Foundation

/// 페이지 HTML 의 `<link rel="icon">` 에서 아이콘 주소를 고른다. Chrome 이 탭에 쓰는 아이콘이 대부분 여기서 온다.
/// 정규식으로 태그만 읽고 스크립트는 실행하지 않는다.
public enum FaviconLinks {
    public struct Candidate: Equatable, Sendable {
        public let url: String // https 주소 또는 data: 주소
        public let rank: Int // 작을수록 먼저 시도한다
    }

    public static let maximumHTMLBytes = 512_000

    /// 받은 HTML 중 아이콘 태그가 있을 수 있는 앞부분(`</head>` 까지)만 남긴다.
    public static func head(of html: String) -> String {
        guard let end = html.range(of: "</head", options: .caseInsensitive) else { return html }
        return String(html[..<end.lowerBound])
    }

    /// pageURL 은 리다이렉트를 따라간 뒤의 최종 주소다. 상대 경로는 이 주소(또는 `<base href>`)를 기준으로 푼다.
    public static func candidates(html: String, pageURL: URL) -> [Candidate] {
        let head = head(of: html)
        var base = pageURL
        if let baseTag = tags(named: "base", in: head).first, let href = baseTag["href"], let resolved = URL(string: decodeEntities(href), relativeTo: pageURL)?.absoluteURL {
            base = resolved
        }
        var seen: Set<String> = []
        var result: [Candidate] = []
        for attributes in tags(named: "link", in: head) {
            let rel = Set((attributes["rel"] ?? "").lowercased().split(whereSeparator: \.isWhitespace).map(String.init))
            guard rel.contains("icon") || rel.contains("apple-touch-icon") || rel.contains("apple-touch-icon-precomposed"), let rawHref = attributes["href"], !rawHref.isEmpty else { continue }
            let href = decodeEntities(rawHref).trimmingCharacters(in: .whitespacesAndNewlines)
            let type = (attributes["type"] ?? "").lowercased()
            if type.contains("svg") || href.lowercased().hasPrefix("data:image/svg") { continue } // 해석기가 SVG 를 그리지 못한다
            let url: String
            if href.lowercased().hasPrefix("data:") {
                guard isSupportedDataURL(href) else { continue }
                url = href
            } else {
                guard let resolved = URL(string: href, relativeTo: base)?.absoluteURL, !resolved.path.lowercased().hasSuffix(".svg"), FaviconPolicy.allowsRedirect(to: resolved) else { continue }
                url = resolved.absoluteString
            }
            guard seen.insert(url).inserted else { continue }
            let touchIcon = !rel.contains("icon")
            result.append(Candidate(url: url, rank: (touchIcon ? 100 : 0) + sizePenalty(attributes["sizes"])))
        }
        return result.enumerated().sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }.map(\.element)
    }

    /// data:image/png;base64,... 처럼 base64 로 적힌 래스터 이미지만 받는다.
    public static func dataURLBytes(_ string: String) -> Data? {
        guard isSupportedDataURL(string), let comma = string.firstIndex(of: ",") else { return nil }
        return Data(base64Encoded: String(string[string.index(after: comma)...]).trimmingCharacters(in: .whitespacesAndNewlines), options: .ignoreUnknownCharacters)
    }

    private static func isSupportedDataURL(_ string: String) -> Bool {
        guard let comma = string.firstIndex(of: ",") else { return false }
        let header = string[..<comma].lowercased()
        return header.hasPrefix("data:image/") && header.hasSuffix(";base64") && !header.contains("svg")
    }

    /// 32px 에 가까운 것을 앞에 둔다. 크기를 적지 않은 아이콘은 보통 16·32px 이라 그 사이로 본다.
    private static func sizePenalty(_ sizes: String?) -> Int {
        let dimensions = (sizes ?? "").lowercased().split(whereSeparator: \.isWhitespace).compactMap { token -> Int? in
            let parts = token.split(separator: "x")
            return parts.count == 2 ? Int(parts[0]) : nil
        }
        guard let largest = dimensions.max() else { return 5 }
        return largest >= 32 ? min(largest / 32, 20) : 10 + (32 - largest) / 8
    }

    private static let tagPattern = try! NSRegularExpression(pattern: "<(link|base)\\b([^>]*)>", options: [.caseInsensitive])
    private static let attributePattern = try! NSRegularExpression(pattern: "([a-zA-Z_:][-a-zA-Z0-9_:.]*)\\s*=\\s*(\"([^\"]*)\"|'([^']*)'|([^\\s\"'>]+))", options: [])

    private static func tags(named name: String, in html: String) -> [[String: String]] {
        let range = NSRange(html.startIndex..., in: html)
        return tagPattern.matches(in: html, range: range).compactMap { match -> [String: String]? in
            guard let tagRange = Range(match.range(at: 1), in: html), html[tagRange].lowercased() == name, let body = Range(match.range(at: 2), in: html) else { return nil }
            let text = String(html[body])
            var attributes: [String: String] = [:]
            for attribute in attributePattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let key = Range(attribute.range(at: 1), in: text) else { continue }
                let value = [3, 4, 5].lazy.compactMap { Range(attribute.range(at: $0), in: text) }.first.map { String(text[$0]) } ?? ""
                attributes[text[key].lowercased()] = attributes[text[key].lowercased()] ?? value
            }
            return attributes
        }
    }

    private static func decodeEntities(_ string: String) -> String {
        string.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&#x2F;", with: "/").replacingOccurrences(of: "&#47;", with: "/").replacingOccurrences(of: "&quot;", with: "\"")
    }
}
