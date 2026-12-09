import AppKit
import ChromeProTabCore

/// 사이트의 파비콘을 받아 메모리에만 둔다. Chrome 처럼 사이트 첫 페이지의 `<link rel="icon">` 을 먼저 보고, 없으면 /favicon.ico 를 쓴다.
/// 탭의 실제 주소(경로·쿼리)는 보내지 않고, 쿠키·디스크 캐시를 쓰지 않는다. 못 받으면 글자 아이콘을 쓴다.
/// 이 앱에서 네트워크를 쓰는 곳은 이 파일뿐이다.
final class FaviconStore {
    var onLoaded: ((String) -> Void)? // 메인 스레드에서 출처를 넘겨 호출

    private enum State {
        case loading
        case loaded(NSImage)
        case failed // 앱이 켜져 있는 동안 다시 시도하지 않는다
    }

    private static let iconSize = NSSize(width: 16, height: 16)
    private static let maximumConcurrent = 4
    private static let maximumLinkAttempts = 3

    private var states: [String: State] = [:] // 메인 스레드 전용
    private var waiting: [String] = [] // 메인 스레드 전용
    private var activeCount = 0 // 메인 스레드 전용
    private var monograms: [String: NSImage] = [:] // 메인 스레드 전용
    let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 6
        configuration.timeoutIntervalForResource = 10
        return URLSession(configuration: configuration)
    }()

    /// 메인 스레드에서 호출한다. 받아 둔 파비콘이 있으면 그것을, 없으면 글자 아이콘을 돌려주고 필요하면 받기 시작한다.
    func icon(forPageURL pageURL: String) -> NSImage {
        if let origin = FaviconPolicy.origin(forPageURL: pageURL) {
            switch states[origin] {
            case .loaded(let image): return image
            case .loading: break
            case .failed: break
            case nil:
                states[origin] = .loading
                waiting.append(origin)
                startNext()
            }
        }
        return monogram(forPageURL: pageURL)
    }

    func origin(forPageURL pageURL: String) -> String? { FaviconPolicy.origin(forPageURL: pageURL) }

    private func startNext() {
        while activeCount < Self.maximumConcurrent, !waiting.isEmpty {
            let origin = waiting.removeFirst()
            activeCount += 1
            Task.detached { [session] in
                let image = await Self.load(origin: origin, session: session)
                await MainActor.run { self.finish(origin: origin, image: image) }
            }
        }
    }

    private func finish(origin: String, image: NSImage?) {
        activeCount -= 1
        if let image {
            states[origin] = .loaded(image)
            onLoaded?(origin)
        } else {
            states[origin] = .failed
        }
        startNext()
    }

    // MARK: - 받기

    static func load(origin: String, session: URLSession, report: ((String) -> Void)? = nil) async -> NSImage? {
        guard let root = URL(string: origin + "/") else { return nil }
        if let (html, finalURL) = await fetch(root, accept: "text/html", limit: FaviconLinks.maximumHTMLBytes, session: session, stopAtHeadEnd: true) {
            let page = String(decoding: html, as: UTF8.self)
            for candidate in FaviconLinks.candidates(html: page, pageURL: finalURL).prefix(maximumLinkAttempts) {
                if let bytes = FaviconLinks.dataURLBytes(candidate.url), let image = decode(bytes) {
                    report?("link")
                    return image
                }
                guard let url = URL(string: candidate.url), url.scheme?.lowercased() == "https" else { continue }
                if let (data, _) = await fetch(url, accept: "image/*", limit: FaviconPolicy.maximumBytes, session: session), let image = decode(data) {
                    report?("link")
                    return image
                }
            }
        }
        guard let fallback = FaviconPolicy.faviconURL(forOrigin: origin), let (data, _) = await fetch(fallback, accept: "image/*", limit: FaviconPolicy.maximumBytes, session: session) else {
            report?("failed")
            return nil
        }
        let image = decode(data)
        report?(image == nil ? "failed" : "favicon.ico")
        return image
    }

    /// 200 응답의 본문을 limit 바이트까지만 받는다. 리다이렉트는 공개 https 주소로 3번까지만 따른다.
    private static func fetch(_ url: URL, accept: String, limit: Int, session: URLSession, stopAtHeadEnd: Bool = false) async -> (Data, URL)? {
        var request = URLRequest(url: url)
        request.setValue(accept, forHTTPHeaderField: "Accept")
        do {
            let (bytes, response) = try await session.bytes(for: request, delegate: RedirectGuard())
            guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.expectedContentLength <= Int64(limit) else {
                Trace.log("favicon fetch \(accept) status=\((response as? HTTPURLResponse)?.statusCode ?? -1) type=\((response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") ?? "-") sameHost=\(response.url?.host == url.host)")
                return nil
            }
            Trace.log("favicon fetch \(accept) 200 type=\(http.value(forHTTPHeaderField: "Content-Type") ?? "-") sameHost=\(http.url?.host == url.host)")
            var data = Data()
            data.reserveCapacity(min(limit, 64_000))
            for try await byte in bytes {
                data.append(byte)
                if data.count > limit { return stopAtHeadEnd ? (data, http.url ?? url) : nil }
                // 아이콘 태그는 <head> 안에 있으므로 </head> 를 만나면 그만 받는다.
                if stopAtHeadEnd, byte == UInt8(ascii: ">"), data.count >= 7, data.suffix(7).lowercased() == "</head>" { break }
            }
            return (data, http.url ?? url)
        } catch {
            Trace.log("favicon fetch \(accept) error=\((error as NSError).domain) \((error as NSError).code)")
            return nil
        }
    }

    private final class RedirectGuard: NSObject, URLSessionTaskDelegate {
        private var count = 0

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? {
            count += 1
            return count <= 3 && request.url.map(FaviconPolicy.allowsRedirect) == true ? request : nil
        }
    }

    /// ImageIO 로 해석해 32px 비트맵으로 줄이고 원본은 버린다. ICO 에 크기가 여러 개면 가장 큰 것을 쓴다.
    private static func decode(_ data: Data) -> NSImage? {
        guard !data.isEmpty, let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { return nil }
        func width(_ index: Int) -> Int { ((CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any])?[kCGImagePropertyPixelWidth] as? Int) ?? 0 }
        let best = (0..<count).max { width($0) < width($1) } ?? 0
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 32, kCGImageSourceCreateThumbnailWithTransform: true]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, best, options as CFDictionary) else { return nil }
        return NSImage(cgImage: image, size: iconSize)
    }

    // MARK: - 글자 아이콘

    private func monogram(forPageURL pageURL: String) -> NSImage {
        let (letter, hue) = FaviconPolicy.monogram(forPageURL: pageURL)
        let key = "\(letter)|\(hue)"
        if let cached = monograms[key] { return cached }
        let image = NSImage(size: Self.iconSize, flipped: false) { rect in
            NSColor(hue: CGFloat(hue) / 360, saturation: 0.45, brightness: 0.62, alpha: 1).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10, weight: .bold), .foregroundColor: NSColor.white]
            let size = (letter as NSString).size(withAttributes: attributes)
            (letter as NSString).draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2), withAttributes: attributes)
            return true
        }
        monograms[key] = image
        return image
    }
}

private extension Data {
    func lowercased() -> String { String(decoding: self, as: UTF8.self).lowercased() }
}
