import Foundation
import Testing
@testable import ChromeProTabCore

@Suite struct PanelDropTests {
    private func tab(_ id: String) -> PanelRow { .tab(windowID: "w", tabID: id, title: id, isActive: false, isFront: false, minimized: false) }
    private func profile(_ id: String?, running: Bool = true) -> PanelRow { .profile(key: id ?? "?", id: id, name: id ?? "미상", tabCount: 1, collapsed: false, running: running) }

    private var rows: [PanelRow] {
        [
            .notice(kind: .info, text: "안내"), // 0
            profile("A"), // 1
            tab("a1"), // 2
            .window(ordinal: 2, tabCount: 1, minimized: false), // 3
            tab("a2"), // 4
            profile("B"), // 5
            tab("b1"), // 6
            profile("C", running: false), // 7
            profile(nil), // 8 프로필 미상
            tab("u1"), // 9
            .incognito(windowIDs: ["x"], tabCount: 1), // 10
        ]
    }

    @Test func droppingOnAnyRowOfASectionTargetsItsHeader() {
        #expect(PanelDrop.target(rows: rows, proposedRow: 2, above: false, sourceProfileID: "B") == .init(headerRow: 1, profileID: "A"))
        #expect(PanelDrop.target(rows: rows, proposedRow: 3, above: false, sourceProfileID: "B") == .init(headerRow: 1, profileID: "A"))
        #expect(PanelDrop.target(rows: rows, proposedRow: 5, above: false, sourceProfileID: "A") == .init(headerRow: 5, profileID: "B"))
        #expect(PanelDrop.target(rows: rows, proposedRow: 6, above: false, sourceProfileID: "A") == .init(headerRow: 5, profileID: "B"))
    }

    @Test func droppingBetweenRowsUsesTheSectionAboveAtBoundaries() {
        #expect(PanelDrop.target(rows: rows, proposedRow: 5, above: true, sourceProfileID: "B") == .init(headerRow: 1, profileID: "A"))
        #expect(PanelDrop.target(rows: rows, proposedRow: 4, above: true, sourceProfileID: "B") == .init(headerRow: 1, profileID: "A"))
        #expect(PanelDrop.target(rows: rows, proposedRow: 6, above: true, sourceProfileID: "A") == .init(headerRow: 5, profileID: "B"))
    }

    @Test func closedProfileIsAValidTarget() {
        #expect(PanelDrop.target(rows: rows, proposedRow: 7, above: false, sourceProfileID: "A") == .init(headerRow: 7, profileID: "C"))
    }

    @Test func sameProfileUnknownNoticeAndIncognitoAreRejected() {
        #expect(PanelDrop.target(rows: rows, proposedRow: 2, above: false, sourceProfileID: "A") == nil)
        #expect(PanelDrop.target(rows: rows, proposedRow: 9, above: false, sourceProfileID: "A") == nil)
        #expect(PanelDrop.target(rows: rows, proposedRow: 0, above: false, sourceProfileID: "A") == nil)
        #expect(PanelDrop.target(rows: rows, proposedRow: 10, above: false, sourceProfileID: "A") == nil)
        #expect(PanelDrop.target(rows: rows, proposedRow: 11, above: true, sourceProfileID: "A") == nil)
        #expect(PanelDrop.target(rows: [], proposedRow: 0, above: false, sourceProfileID: nil) == nil)
    }

    @Test func sectionRangeCoversHeaderAndItsRowsOnly() {
        #expect(PanelDrop.sectionRange(rows: rows, headerRow: 1) == 1...4)
        #expect(PanelDrop.sectionRange(rows: rows, headerRow: 5) == 5...6)
        #expect(PanelDrop.sectionRange(rows: rows, headerRow: 7) == 7...7)
        #expect(PanelDrop.sectionRange(rows: rows, headerRow: 8) == 8...9)
        #expect(PanelDrop.sectionRange(rows: rows, headerRow: 2) == nil)
        #expect(PanelDrop.sectionRange(rows: rows, headerRow: 99) == nil)
    }

    @Test func onlyWebAddressesCanBeMoved() {
        #expect(PanelDrop.isMovable(url: "https://example.com/a"))
        #expect(PanelDrop.isMovable(url: "HTTP://example.com"))
        #expect(!PanelDrop.isMovable(url: "chrome://settings/"))
        #expect(!PanelDrop.isMovable(url: "chrome-extension://abc/page.html"))
        #expect(!PanelDrop.isMovable(url: "file:///tmp/a.html"))
        #expect(!PanelDrop.isMovable(url: ""))
    }
}
