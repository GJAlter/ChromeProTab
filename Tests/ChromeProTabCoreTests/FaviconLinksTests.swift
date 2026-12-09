import Foundation
import Testing
@testable import ChromeProTabCore

@Suite struct FaviconLinksTests {
    private let page = URL(string: "https://app.example.com/login?next=%2Fhome")!

    @Test func resolvesRelativeAndAbsoluteIconLinks() {
        let html = """
        <html><head>
        <link rel="stylesheet" href="/a.css">
        <link rel="icon" type="image/png" sizes="32x32" href="/static/icon-32.png">
        <LINK REL='shortcut icon' HREF='https://cdn.example.net/fav.ico'>
        </head><body><link rel="icon" href="/body-only.png"></body></html>
        """
        #expect(FaviconLinks.candidates(html: html, pageURL: page).map(\.url) == ["https://app.example.com/static/icon-32.png", "https://cdn.example.net/fav.ico"])
    }

    @Test func prefersIconNearThirtyTwoAndPutsTouchIconsLast() {
        let html = """
        <link rel="apple-touch-icon" href="/touch.png">
        <link rel="icon" sizes="16x16" href="/16.png">
        <link rel="icon" sizes="192x192" href="/192.png">
        <link rel="icon" sizes="32x32" href="/32.png">
        """
        #expect(FaviconLinks.candidates(html: html, pageURL: page).map(\.url) == ["https://app.example.com/32.png", "https://app.example.com/192.png", "https://app.example.com/16.png", "https://app.example.com/touch.png"])
    }

    @Test func skipsSVGAndNonPublicOrNonHTTPSTargets() {
        let html = """
        <link rel="icon" type="image/svg+xml" href="/logo.svg">
        <link rel="icon" href="/other.svg">
        <link rel="icon" href="http://example.com/plain.ico">
        <link rel="icon" href="https://192.168.0.1/lan.ico">
        <link rel="mask-icon" href="/mask.png">
        <link rel="icon" href="javascript:alert(1)">
        """
        #expect(FaviconLinks.candidates(html: html, pageURL: page).isEmpty)
    }

    @Test func honorsBaseHrefAndEntities() {
        let html = #"<base href="https://static.example.org/v2/"><link rel="icon" href="img/fav.png?a=1&amp;b=2">"#
        #expect(FaviconLinks.candidates(html: html, pageURL: page).map(\.url) == ["https://static.example.org/v2/img/fav.png?a=1&b=2"])
    }

    @Test func acceptsBase64RasterDataURLs() {
        let png = Data([0x89, 0x50, 0x4E, 0x47]).base64EncodedString()
        let html = """
        <link rel="icon" href="data:image/png;base64,\(png)">
        <link rel="icon" href="data:image/svg+xml;base64,PHN2Zz4=">
        <link rel="icon" href="data:image/png,notbase64">
        """
        let candidates = FaviconLinks.candidates(html: html, pageURL: page)
        #expect(candidates.count == 1)
        #expect(FaviconLinks.dataURLBytes(candidates[0].url) == Data([0x89, 0x50, 0x4E, 0x47]))
    }

    @Test func noLinksMeansNoCandidates() {
        #expect(FaviconLinks.candidates(html: "<html><head><title>x</title></head></html>", pageURL: page).isEmpty)
        #expect(FaviconLinks.candidates(html: "", pageURL: page).isEmpty)
    }
}
