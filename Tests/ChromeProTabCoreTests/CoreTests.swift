import Foundation
import Testing
@testable import ChromeProTabCore

private let frameA = WindowFrame(left: 0, top: 30, right: 1000, bottom: 800)
private let frameB = WindowFrame(left: 100, top: 30, right: 1100, bottom: 800)

private func window(_ id: String, title: String, url: String = "https://example.com/", frame: WindowFrame = frameA, zIndex: Int = 1, minimized: Bool = false) -> ChromeWindow {
    ChromeWindow(id: id, zIndex: zIndex, frame: frame, minimized: minimized, activeTabIndex: 1, tabs: [ChromeTab(id: id + "-t", title: title, url: url)])
}

private let profiles = [
    ChromeProfile(id: "Default", name: "민수", expectedDisplayNames: ["민수"]),
    ChromeProfile(id: "Profile 1", name: "개인", expectedDisplayNames: ["민수 (개인)", "김민수 (개인)"]),
    ChromeProfile(id: "Profile 2", name: "회사", expectedDisplayNames: ["김민수 책임 (회사)"]),
]

@Suite struct LocalStateTests {
    @Test func sameNamesCollapseToOne() {
        #expect(LocalState.expectedDisplayNames(localName: "민수", gaiaNames: ["민수", "김민수"], usesDefaultName: false) == ["민수", "김민수 (민수)"])
    }

    @Test func differentNamesUseParentheses() {
        #expect(LocalState.expectedDisplayNames(localName: "개인", gaiaNames: ["민수"], usesDefaultName: false) == ["민수 (개인)"])
    }

    @Test func defaultNameShowsAccountNameOnly() {
        #expect(LocalState.expectedDisplayNames(localName: "사용자 1", gaiaNames: ["민수"], usesDefaultName: true) == ["민수"])
    }

    @Test func noAccountUsesLocalName() {
        #expect(LocalState.expectedDisplayNames(localName: "게스트용", gaiaNames: ["", ""], usesDefaultName: false) == ["게스트용"])
    }

    @Test func parsesAndSortsProfiles() {
        let json = """
        {"profile":{"info_cache":{
          "Profile 10":{"name":"열"},
          "Profile 2":{"name":"회사","gaia_given_name":"김민수 책임","is_using_default_name":false},
          "Default":{"name":"민수","gaia_given_name":"민수","gaia_name":"김민수","is_using_default_name":0}
        }}}
        """
        let parsed = LocalState.profiles(from: Data(json.utf8))
        #expect(parsed.map(\.id) == ["Default", "Profile 2", "Profile 10"])
        #expect(parsed[1].expectedDisplayNames == ["김민수 책임 (회사)"])
        #expect(parsed[2].expectedDisplayNames == ["열"])
    }

    @Test func malformedJSONGivesNoProfiles() {
        #expect(LocalState.profiles(from: Data("not json".utf8)).isEmpty)
    }
}

@Suite struct AXTitleTests {
    @Test func splitsAtLastMarker() {
        let parts = AXTitle.split("A - Chrome - B - Chrome - 민수 (개인)")
        #expect(parts.tabTitle == "A - Chrome - B")
        #expect(parts.displayName == "민수 (개인)")
    }

    @Test func noMarkerMeansNoProfile() {
        #expect(AXTitle.split("그냥 제목").displayName == nil)
    }
}

@Suite struct ProfileResolverTests {
    @Test func exactNameDistinguishesProfilesSharingAName() {
        var resolver = ProfileResolver()
        let windows = [window("1", title: "메일"), window("2", title: "뉴스", frame: frameB)]
        let ax = [
            AXWindowInfo(title: "메일 - Chrome - 민수", documentURL: nil, frame: frameA),
            AXWindowInfo(title: "뉴스 - Chrome - 민수 (개인)", documentURL: nil, frame: frameB),
        ]
        resolver.resolve(windows: windows, axWindows: ax, profiles: profiles)
        #expect(resolver.profileIDByWindow == ["1": "Default", "2": "Profile 1"])
    }

    @Test func sameFrameWindowsAreSeparatedByTitle() {
        var resolver = ProfileResolver()
        let windows = [window("1", title: "확장 프로그램", url: "chrome://extensions/"), window("2", title: "새 탭", url: "chrome://newtab/")]
        let ax = [
            AXWindowInfo(title: "확장 프로그램 - Chrome - 김민수 책임 (회사)", documentURL: "chrome://extensions/", frame: frameA),
            AXWindowInfo(title: "새 탭 - Chrome - 민수", documentURL: "chrome://newtab/", frame: frameA),
        ]
        resolver.resolve(windows: windows, axWindows: ax, profiles: profiles)
        #expect(resolver.profileIDByWindow == ["1": "Profile 2", "2": "Default"])
    }

    @Test func identicalWindowsInDifferentProfilesStayUnresolved() {
        var resolver = ProfileResolver()
        let windows = [window("1", title: "새 탭", url: "chrome://newtab/"), window("2", title: "새 탭", url: "chrome://newtab/")]
        let ax = [
            AXWindowInfo(title: "새 탭 - Chrome - 민수", documentURL: "chrome://newtab/", frame: frameA),
            AXWindowInfo(title: "새 탭 - Chrome - 민수 (개인)", documentURL: "chrome://newtab/", frame: frameA),
        ]
        resolver.resolve(windows: windows, axWindows: ax, profiles: profiles)
        #expect(resolver.profileIDByWindow.isEmpty)
        #expect(resolver.hasUnresolved(windows))
    }

    @Test func shiftedFramesIdentifyOtherwiseIdenticalWindows() {
        var resolver = ProfileResolver()
        let windows = [window("1", title: "새 탭", url: "chrome://newtab/"), window("2", title: "새 탭", url: "chrome://newtab/")]
        let shiftedOne = WindowFrame(left: 1, top: 30, right: 1001, bottom: 800), shiftedTwo = WindowFrame(left: 2, top: 30, right: 1002, bottom: 800)
        let ax = [
            AXWindowInfo(title: "새 탭 - Chrome - 민수 (개인)", documentURL: "chrome://newtab/", frame: shiftedOne),
            AXWindowInfo(title: "새 탭 - Chrome - 민수", documentURL: "chrome://newtab/", frame: shiftedTwo),
            AXWindowInfo(title: "새 탭 - Chrome - 김민수 책임 (회사)", documentURL: "chrome://newtab/", frame: frameA),
        ]
        resolver.assign(shiftedFrames: ["1": shiftedOne, "2": shiftedTwo], axWindows: ax, profiles: profiles)
        #expect(resolver.profileIDByWindow == ["1": "Profile 1", "2": "Default"])
        #expect(resolver.hasUnresolved(windows) == false)
    }

    @Test func shiftedFrameSharedByTwoWindowsOrUnknownNameIsNotAssigned() {
        var resolver = ProfileResolver()
        let shifted = WindowFrame(left: 1, top: 30, right: 1001, bottom: 800)
        let twins = [AXWindowInfo(title: "새 탭 - Chrome - 민수", documentURL: nil, frame: shifted), AXWindowInfo(title: "새 탭 - Chrome - 민수 (개인)", documentURL: nil, frame: shifted)]
        resolver.assign(shiftedFrames: ["1": shifted], axWindows: twins, profiles: profiles)
        resolver.assign(shiftedFrames: ["2": shifted], axWindows: [AXWindowInfo(title: "새 탭 - Chrome - 모르는 이름", documentURL: nil, frame: shifted)], profiles: profiles)
        resolver.assign(shiftedFrames: ["3": shifted], axWindows: [], profiles: profiles)
        #expect(resolver.profileIDByWindow.isEmpty)
    }

    @Test func incompleteAXListDoesNotAssignTwoWindowsToOneAXWindow() {
        var resolver = ProfileResolver()
        let windows = [window("1", title: "새 탭"), window("2", title: "새 탭")]
        resolver.resolve(windows: windows, axWindows: [AXWindowInfo(title: "새 탭 - Chrome - 민수", documentURL: nil, frame: frameA)], profiles: profiles)
        #expect(resolver.profileIDByWindow.isEmpty)
    }

    @Test func alreadyResolvedTwinStillCountsAsRival() {
        var resolver = ProfileResolver()
        resolver.resolve(windows: [window("1", title: "새 탭")], axWindows: [AXWindowInfo(title: "새 탭 - Chrome - 민수", documentURL: nil, frame: frameA)], profiles: profiles)
        #expect(resolver.profileIDByWindow == ["1": "Default"])
        resolver.resolve(windows: [window("1", title: "새 탭"), window("2", title: "새 탭")], axWindows: [AXWindowInfo(title: "새 탭 - Chrome - 민수", documentURL: nil, frame: frameA)], profiles: profiles)
        #expect(resolver.profileIDByWindow == ["1": "Default"])
    }

    @Test func identicalWindowsInSameProfileResolve() {
        var resolver = ProfileResolver()
        let windows = [window("1", title: "새 탭"), window("2", title: "새 탭")]
        let ax = [
            AXWindowInfo(title: "새 탭 - Chrome - 민수", documentURL: nil, frame: frameA),
            AXWindowInfo(title: "새 탭 - Chrome - 민수", documentURL: nil, frame: frameA),
        ]
        resolver.resolve(windows: windows, axWindows: ax, profiles: profiles)
        #expect(resolver.profileIDByWindow == ["1": "Default", "2": "Default"])
    }

    @Test func mediaStateSuffixStillMatches() {
        var resolver = ProfileResolver()
        resolver.resolve(windows: [window("1", title: "음악")], axWindows: [AXWindowInfo(title: "음악 - 오디오 재생 중 - Chrome - 민수", documentURL: nil, frame: frameA)], profiles: profiles)
        #expect(resolver.profileIDByWindow == ["1": "Default"])
    }

    @Test func unknownDisplayNameStaysUnresolved() {
        var resolver = ProfileResolver()
        resolver.resolve(windows: [window("1", title: "메일")], axWindows: [AXWindowInfo(title: "메일 - Chrome - 모르는 이름", documentURL: nil, frame: frameA)], profiles: profiles)
        #expect(resolver.profileIDByWindow.isEmpty)
    }

    @Test func cacheSurvivesTitleChangeAndIsPrunedWithWindow() {
        var resolver = ProfileResolver()
        resolver.resolve(windows: [window("1", title: "메일")], axWindows: [AXWindowInfo(title: "메일 - Chrome - 민수", documentURL: nil, frame: frameA)], profiles: profiles)
        resolver.resolve(windows: [window("1", title: "다른 제목")], axWindows: [], profiles: profiles)
        #expect(resolver.profileIDByWindow == ["1": "Default"])
        resolver.prune(keeping: [])
        #expect(resolver.profileIDByWindow.isEmpty)
    }
}

@Suite struct PanelRowsTests {
    @Test func groupsByProfileAndMarksFrontTab() {
        let windows = [window("1", title: "메일", zIndex: 5), window("2", title: "뉴스", zIndex: 1), window("3", title: "문서", zIndex: 9)]
        let rows = PanelRows.build(windows: windows, profileIDByWindow: ["1": "Default", "2": "Default", "3": "Profile 1"], profiles: profiles, collapsed: [])
        #expect(rows == [
            .profile(key: "Default", id: "Default", name: "민수", tabCount: 2, collapsed: false, running: true),
            .window(ordinal: 1, tabCount: 1, minimized: false),
            .tab(windowID: "1", tabID: "1-t", title: "메일", isActive: true, isFront: false, minimized: false),
            .window(ordinal: 2, tabCount: 1, minimized: false),
            .tab(windowID: "2", tabID: "2-t", title: "뉴스", isActive: true, isFront: true, minimized: false),
            .profile(key: "Profile 1", id: "Profile 1", name: "개인", tabCount: 1, collapsed: false, running: true),
            .tab(windowID: "3", tabID: "3-t", title: "문서", isActive: true, isFront: false, minimized: false),
            .profile(key: "Profile 2", id: "Profile 2", name: "회사", tabCount: 0, collapsed: false, running: false),
        ])
    }

    @Test func collapsedProfileHidesTabsAndUnknownGoesLast() {
        let windows = [window("1", title: "메일"), window("2", title: "미상")]
        let rows = PanelRows.build(windows: windows, profileIDByWindow: ["1": "Default"], profiles: profiles, collapsed: ["Default"])
        #expect(rows.first == .profile(key: "Default", id: "Default", name: "민수", tabCount: 1, collapsed: true, running: true))
        #expect(rows.suffix(2) == [
            .profile(key: PanelRows.unknownProfileKey, id: nil, name: "프로필 미상", tabCount: 1, collapsed: false, running: true),
            .tab(windowID: "2", tabID: "2-t", title: "미상", isActive: true, isFront: false, minimized: false),
        ])
    }

    @Test func emptyTitleFallsBackToURLAndLongTitleIsCut() {
        #expect(PanelRows.displayTitle(ChromeTab(id: "1", title: "", url: "https://a.example/")) == "https://a.example/")
        #expect(PanelRows.displayTitle(ChromeTab(id: "1", title: String(repeating: "가", count: 600), url: "")).count == PanelRows.maxTitleLength)
        #expect(PanelRows.displayTitle(ChromeTab(id: "1", title: "두\n줄", url: "")) == "두 줄")
    }
}

@Suite struct PanelRowsSearchTests {
    private let windows = [
        ChromeWindow(id: "1", zIndex: 1, frame: WindowFrame(left: 0, top: 0, right: 10, bottom: 10), minimized: false, activeTabIndex: 2, tabs: [
            ChromeTab(id: "a", title: "메일 - Office", url: "https://mail.example.com/"),
            ChromeTab(id: "b", title: "Grafana 대시보드", url: "https://grafana.example.com/d/1"),
        ]),
        ChromeWindow(id: "2", zIndex: 2, frame: WindowFrame(left: 0, top: 0, right: 10, bottom: 10), minimized: false, activeTabIndex: 1, tabs: [ChromeTab(id: "c", title: "뉴스", url: "https://news.example.com/")]),
    ]
    private let profiles = [ChromeProfile(id: "A", name: "A", expectedDisplayNames: ["A"]), ChromeProfile(id: "B", name: "B", expectedDisplayNames: ["B"]), ChromeProfile(id: "C", name: "C", expectedDisplayNames: ["C"])]
    private let mapping = ["1": "A", "2": "B"]

    @Test func matchesTitleOrURLIgnoringCaseAndShowsOnlyMatchingProfiles() {
        let rows = PanelRows.build(windows: windows, profileIDByWindow: mapping, profiles: profiles, collapsed: ["A"], query: "GRAFANA")
        #expect(rows == [
            .profile(key: "A", id: "A", name: "A", tabCount: 1, collapsed: false, running: true),
            .tab(windowID: "1", tabID: "b", title: "Grafana 대시보드", isActive: true, isFront: true, minimized: false),
        ])
        #expect(PanelRows.build(windows: windows, profileIDByWindow: mapping, profiles: profiles, collapsed: [], query: "news.example").count == 2)
    }

    @Test func allTermsMustMatch() {
        #expect(PanelRows.build(windows: windows, profileIDByWindow: mapping, profiles: profiles, collapsed: [], query: "메일 office").count == 2)
        #expect(PanelRows.build(windows: windows, profileIDByWindow: mapping, profiles: profiles, collapsed: [], query: "메일 grafana") == [.notice(kind: .info, text: "일치하는 탭이 없습니다.")])
    }

    @Test func blankQueryShowsEverythingIncludingClosedProfiles() {
        let rows = PanelRows.build(windows: windows, profileIDByWindow: mapping, profiles: profiles, collapsed: [], query: "   ")
        #expect(rows.count == 6)
        #expect(rows.last == .profile(key: "C", id: "C", name: "C", tabCount: 0, collapsed: false, running: false))
    }

    @Test func incognitoWindowsAreOnlyCountedAndHiddenWhileSearching() {
        let incognito = [IncognitoWindow(id: "9", zIndex: 3, minimized: false, tabCount: 2), IncognitoWindow(id: "10", zIndex: 4, minimized: true, tabCount: 3)]
        let rows = PanelRows.build(windows: windows, profileIDByWindow: mapping, profiles: profiles, collapsed: [], incognito: incognito)
        #expect(rows.last == .incognito(windowIDs: ["9", "10"], tabCount: 5))
        let searching = PanelRows.build(windows: windows, profileIDByWindow: mapping, profiles: profiles, collapsed: [], query: "grafana", incognito: incognito)
        #expect(!searching.contains(.incognito(windowIDs: ["9", "10"], tabCount: 5)))
        #expect(ProfileStyle.profileKeys(for: rows).last == "")
    }

    @Test func hiddenProfilesAreLeftOut() {
        let rows = PanelRows.build(windows: [windows[0]], profileIDByWindow: mapping, profiles: profiles, collapsed: [], hidden: ["B", "C"])
        #expect(rows.count == 3)
        #expect(rows.first == .profile(key: "A", id: "A", name: "A", tabCount: 2, collapsed: false, running: true))
    }
}
