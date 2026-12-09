import Foundation

/// 파비콘을 받아 올 대상을 정한다. 브라우저가 이미 접속 중인 사이트 자신의 https 주소로만 요청하고, 제3자 서비스는 쓰지 않는다.
public enum FaviconPolicy {
    public static let maximumBytes = 200_000

    /// 탭 URL 에서 파비콘을 요청할 출처("https://host[:port]")를 구한다. 받지 않을 주소면 nil.
    public static func origin(forPageURL string: String) -> String? {
        guard let components = URLComponents(string: string), components.scheme?.lowercased() == "https", let host = components.host?.lowercased(), isPublicHost(host) else { return nil }
        if let port = components.port, port != 443 { return "https://\(host):\(port)" }
        return "https://\(host)"
    }

    public static func faviconURL(forOrigin origin: String) -> URL? { URL(string: origin + "/favicon.ico") }

    /// 리다이렉트를 따라갈지. 같은 규칙을 통과하는 https 주소만 허용한다.
    public static func allowsRedirect(to url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
        return isPublicHost(host)
    }

    /// localhost, 점 없는 이름, .local, IP 주소(사설·루프백·IPv6 전부)는 로컬·내부망 장비일 수 있어 건너뛴다.
    public static func isPublicHost(_ host: String) -> Bool {
        guard !host.isEmpty, host.contains("."), !host.contains(":"), host != "localhost", !host.hasSuffix(".localhost"), !host.hasSuffix(".local") else { return false }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        if parts.count == 4, let octets = Optional(parts.compactMap { UInt8($0) }), octets.count == 4 {
            switch (octets[0], octets[1]) {
            case (0, _), (10, _), (127, _), (169, 254), (192, 168): return false
            case (172, 16...31), (100, 64...127): return false
            default: return true
            }
        }
        return true
    }

    /// 파비콘이 없을 때 쓸 글자와 색상(0..<360). 주소가 같으면 항상 같은 결과다.
    public static func monogram(forPageURL string: String) -> (letter: String, hue: Int) {
        let host = URLComponents(string: string)?.host?.lowercased() ?? ""
        let name = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        let letter = name.first { $0.isLetter || $0.isNumber }.map { String($0).uppercased() } ?? "•"
        var hash: UInt32 = 2_166_136_261
        for byte in name.utf8 { hash = (hash ^ UInt32(byte)) &* 16_777_619 }
        return (letter, Int(hash % 360))
    }
}
