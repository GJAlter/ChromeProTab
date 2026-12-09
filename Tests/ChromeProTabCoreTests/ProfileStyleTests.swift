import Foundation
import Testing
@testable import ChromeProTabCore

@Suite struct ProfileStyleTests {
    @Test func shortNameUsesTextInTrailingParentheses() {
        #expect(ProfileStyle.shortName("민수 (개인)") == "개인")
        #expect(ProfileStyle.shortName("김민수 책임 (example.co.kr)") == "example.co.kr")
        #expect(ProfileStyle.shortName("민수") == "민수")
        #expect(ProfileStyle.shortName("이름 (a) (b)") == "b")
        #expect(ProfileStyle.shortName("이상한 ()") == "이상한 ()")
        #expect(ProfileStyle.shortName("(괄호만)") == "(괄호만)")
    }

    @Test func aliasWinsAndCollidingShortNamesStayFull() {
        let ids = ["민수", "민수 (개인)", "영희 (개인)", "김민수 (회사)"]
        let names = ProfileStyle.displayNames(profileIDs: ids, aliases: ["민수": "기본"])
        #expect(names == ["민수": "기본", "민수 (개인)": "민수 (개인)", "영희 (개인)": "영희 (개인)", "김민수 (회사)": "회사"])
    }

    @Test func aliasedProfileDoesNotCountAsCollision() {
        let names = ProfileStyle.displayNames(profileIDs: ["민수 (개인)", "영희 (개인)"], aliases: ["영희 (개인)": "가족"])
        #expect(names == ["민수 (개인)": "개인", "영희 (개인)": "가족"])
    }

    @Test func newProfilesGetUnusedColorsAndExistingOnesKeepTheirs() {
        let first = ProfileStyle.assignColors(profileIDs: ["a", "b", "c"], existing: [:], paletteCount: 10)
        #expect(first == ["a": 0, "b": 1, "c": 2])
        let later = ProfileStyle.assignColors(profileIDs: ["new", "a", "b", "c"], existing: ["a": 0, "b": 5, "c": 2], paletteCount: 10)
        #expect(later == ["a": 0, "b": 5, "c": 2, "new": 1])
    }

    @Test func colorsWrapWhenPaletteIsExhausted() {
        let colors = ProfileStyle.assignColors(profileIDs: ["a", "b", "c"], existing: [:], paletteCount: 2)
        #expect(colors["a"] == 0)
        #expect(colors["b"] == 1)
        #expect((0..<2).contains(colors["c"] ?? -1))
    }

    @Test func rowsInheritTheKeyOfTheirProfileSection() {
        let rows: [PanelRow] = [
            .notice(kind: .info, text: "안내"),
            .profile(key: "A", id: "A", name: "A", tabCount: 1, collapsed: false, running: true),
            .window(ordinal: 1, tabCount: 1, minimized: false),
            .tab(windowID: "1", tabID: "t", title: "탭", isActive: true, isFront: true, minimized: false),
            .profile(key: "?", id: nil, name: "프로필 미상", tabCount: 0, collapsed: false, running: true),
        ]
        #expect(ProfileStyle.profileKeys(for: rows) == ["", "A", "A", "A", "?"])
    }
}
