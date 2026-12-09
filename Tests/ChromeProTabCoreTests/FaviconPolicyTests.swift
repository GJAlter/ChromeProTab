import Foundation
import Testing
@testable import ChromeProTabCore

@Suite struct FaviconPolicyTests {
    @Test func usesOnlyTheSiteOwnHTTPSOrigin() {
        #expect(FaviconPolicy.origin(forPageURL: "https://www.Example.com/a/b?token=secret#x") == "https://www.example.com")
        #expect(FaviconPolicy.origin(forPageURL: "https://example.com:8443/path") == "https://example.com:8443")
        #expect(FaviconPolicy.origin(forPageURL: "https://example.com:443/") == "https://example.com")
        #expect(FaviconPolicy.faviconURL(forOrigin: "https://example.com")?.absoluteString == "https://example.com/favicon.ico")
    }

    @Test func skipsNonHTTPSAndBrowserPages() {
        for url in ["http://example.com/", "chrome://extensions/", "chrome-extension://abc/page.html", "file:///Users/me/a.html", "about:blank", "", "not a url"] {
            #expect(FaviconPolicy.origin(forPageURL: url) == nil)
        }
    }

    @Test func skipsLocalAndPrivateHosts() {
        for host in ["localhost", "dev.localhost", "printer.local", "intranet", "127.0.0.1", "10.1.2.3", "172.16.0.1", "172.31.255.255", "192.168.0.10", "169.254.1.1", "100.64.0.1", "0.0.0.0", "[::1]", "[fe80::1]"] {
            #expect(FaviconPolicy.origin(forPageURL: "https://\(host)/") == nil, "\(host)")
        }
    }

    @Test func allowsPublicHostsIncludingPublicIPs() {
        for host in ["example.com", "sub.example.co.kr", "8.8.8.8", "172.32.0.1", "100.128.0.1"] {
            #expect(FaviconPolicy.origin(forPageURL: "https://\(host)/") == "https://\(host)", "\(host)")
        }
    }

    @Test func redirectsMustStayPublicHTTPS() {
        #expect(FaviconPolicy.allowsRedirect(to: URL(string: "https://cdn.example.com/icon.png")!))
        #expect(!FaviconPolicy.allowsRedirect(to: URL(string: "http://example.com/favicon.ico")!))
        #expect(!FaviconPolicy.allowsRedirect(to: URL(string: "https://192.168.0.1/favicon.ico")!))
        #expect(!FaviconPolicy.allowsRedirect(to: URL(string: "file:///etc/passwd")!))
    }

    @Test func monogramIsStableAndIgnoresWWW() {
        let first = FaviconPolicy.monogram(forPageURL: "https://www.example.com/a")
        let second = FaviconPolicy.monogram(forPageURL: "https://example.com/b")
        #expect(first.letter == "E")
        #expect(first == second)
        #expect((0..<360).contains(first.hue))
        #expect(FaviconPolicy.monogram(forPageURL: "chrome://extensions/").letter == "E")
        #expect(FaviconPolicy.monogram(forPageURL: "about:blank").letter == "•")
    }
}
