import AppKit
import ChromeProTabCore

/// 개발 중 확인용 명령. 탭 제목과 URL 은 출력하지 않는다.
enum DevTools {
    /// --dump: 수집 결과 요약과 소요 시간.
    static func dump() {
        let source = AppleEventTabSource()
        for round in 1...3 {
            let started = Date()
            let snapshot = source.collect()
            let elapsed = Int(Date().timeIntervalSince(started) * 1000)
            print("round \(round): \(elapsed)ms status=\(snapshot.status) accessibility=\(snapshot.accessibilityTrusted) windows=\(snapshot.windows.count) tabs=\(snapshot.windows.reduce(0) { $0 + $1.tabs.count }) incognito=\(snapshot.incognito.map { "\($0.id):\($0.tabCount)tabs" })")
            guard round == 3 else { continue }
            for window in snapshot.windows {
                print("  window \(window.id) z=\(window.zIndex) tabs=\(window.tabs.count) active=\(window.activeTabIndex) minimized=\(window.minimized) frame=\(window.frame.left),\(window.frame.top),\(window.frame.right),\(window.frame.bottom) profile=\(snapshot.profileIDByWindow[window.id] ?? "?")")
            }
            let rows = PanelRows.build(windows: snapshot.windows, profileIDByWindow: snapshot.profileIDByWindow, profiles: snapshot.profiles, collapsed: [])
            print("  rows=\(rows.count) profiles=\(snapshot.profiles.map(\.id))")
            guard CommandLine.arguments.contains("--activate") else { continue }
            // 이미 맨 앞인 창의 활성 탭을 다시 활성화한다. 화면 변화 없이 전환 경로만 확인한다.
            if let front = snapshot.windows.filter({ !$0.minimized }).min(by: { $0.zIndex < $1.zIndex }), let tab = front.activeTab {
                do {
                    try ChromeEvents().activate(tabID: tab.id, windowID: front.id)
                    print("  activate(no-op): ok")
                } catch {
                    print("  activate(no-op): \(error)")
                }
            }
        }
    }

    /// --favicons: 지금 열린 탭의 사이트마다 파비콘을 어디서 받았는지 센다. 주소는 출력하지 않는다.
    static func favicons() {
        let origins = Set(((try? ChromeEvents().fetchWindows()) ?? []).flatMap { $0.tabs.compactMap { FaviconPolicy.origin(forPageURL: $0.url) } })
        let store = FaviconStore()
        let counts = Counts()
        let group = DispatchGroup()
        for origin in origins {
            group.enter()
            Task.detached {
                let image = await FaviconStore.load(origin: origin, session: store.session) { counts.add($0) }
                _ = image
                group.leave()
            }
        }
        group.wait()
        print("사이트 \(origins.count)곳: \(counts.snapshot().sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ", "))")
    }

    private final class Counts: @unchecked Sendable {
        private var values: [String: Int] = [:]
        private let lock = NSLock()
        func add(_ key: String) { lock.lock(); values[key, default: 0] += 1; lock.unlock() }
        func snapshot() -> [String: Int] { lock.lock(); defer { lock.unlock() }; return values }
    }

    /// --close-test: 뒤에 있는 창에 빈 탭을 하나 만들고, 그 탭만 정확히 닫히는지 본다.
    static func closeTest() {
        let events = ChromeEvents()
        do {
            let before = try events.fetchWindows()
            let front = before.filter { !$0.minimized }.min { $0.zIndex < $1.zIndex }?.id
            guard let target = before.first(where: { $0.id != front }) ?? before.first, let number = Int(target.id) else {
                print("창 없음")
                return
            }
            var error: NSDictionary?
            NSAppleScript(source: "tell application \"Google Chrome\" to make new tab at end of tabs of (first window whose id is \(number)) with properties {URL:\"about:blank\"}")?.executeAndReturnError(&error)
            if let error { print("탭 생성 실패: \(error[NSAppleScript.errorNumber] ?? "?")") }
            let beforeIDs = Set(target.tabs.map(\.id))
            guard let created = try events.fetchWindows().first(where: { $0.id == target.id })?.tabs.first(where: { !beforeIDs.contains($0.id) }) else {
                print("새 탭을 찾지 못함")
                return
            }
            try events.closeTab(tabID: created.id, windowID: target.id)
            let afterTabs = try events.fetchWindows().first { $0.id == target.id }?.tabs.map(\.id) ?? []
            print("창 \(target.id): 전=\(target.tabs.map(\.id)) 만든 탭=\(created.id) 후=\(afterTabs) → 원래대로=\(afterTabs == target.tabs.map(\.id))")
        } catch {
            print("실패: \(error)")
        }
    }

    /// --route <주소> [--close]: 저장된 규칙으로 링크를 실제로 열어 보고 결과를 출력한다. --close 면 새로 만든 탭을 닫는다.
    static func route(_ address: String, closeAfter: Bool) {
        guard let url = URL(string: address) else { return print("주소 형식 오류") }
        let source = AppleEventTabSource()
        let settings = LinkSettingsStore().settings
        var finished = false
        source.openLink(url, switchToExisting: settings.switchToExistingTab, decide: { snapshot, front in
            let decision = LinkRules.decide(url, settings: settings, frontProfile: front, knownProfiles: Set(snapshot.profiles.map(\.id)))
            print("결정: \(decision) (맨 앞 프로필: \(front ?? "없음"))")
            return decision
        }, ask: {
            print("선택 창을 띄울 차례(개발 명령에서는 띄우지 않음)")
        }, completion: { outcome in
            print("결과: \(outcome)")
            if closeAfter, case .newTab(let windowID, let tabID?) = outcome {
                try? ChromeEvents().closeTab(tabID: tabID, windowID: windowID)
                print("만든 탭을 닫음")
            }
            finished = true
        })
        let deadline = Date().addingTimeInterval(20)
        while !finished && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
    }

    /// --move-test [--copy]: 한 프로필 창에 example.com 탭을 만들어 다른 프로필로 옮기고, 결과를 확인한 뒤 만든 탭을 모두 닫는다.
    static func moveTest(copy: Bool) {
        let events = ChromeEvents()
        let source = AppleEventTabSource()
        let snapshot = source.collect()
        let mapping = snapshot.profileIDByWindow
        let windows = snapshot.windows.filter { !$0.minimized && mapping[$0.id] != nil }
        guard let from = windows.max(by: { $0.zIndex < $1.zIndex }), let fromProfile = mapping[from.id],
              let to = windows.first(where: { mapping[$0.id] != fromProfile }), let toProfile = mapping[to.id] else { return print("프로필이 다른 창 두 개가 필요함") }
        let address = "https://example.com/?chromeprotab-move-test"
        guard let made = try? events.makeTab(url: address, windowID: from.id), let url = URL(string: address) else { return print("시험 탭을 만들지 못함") }
        print("시험 탭 생성: 창 \(from.id)(\(fromProfile == toProfile ? "?" : "출발 프로필")) → 대상 프로필 창 \(to.id), 복사=\(copy)")
        var finished = false
        source.moveTab(url: url, tabID: made, windowID: from.id, to: toProfile, keepOriginal: copy, switchToExisting: true) { outcome in
            let after = (try? events.fetchWindows()) ?? []
            let originalExists = after.first { $0.id == from.id }?.tabs.contains { $0.id == made } ?? false
            let targetTabs = after.filter { mapping[$0.id] == toProfile }.flatMap { w in w.tabs.filter { $0.url.contains("chromeprotab-move-test") }.map { (w.id, $0.id) } }
            print("결과: \(outcome) / 원래 탭 남음=\(originalExists) / 대상 프로필에 열린 시험 탭 \(targetTabs.count)개")
            for (windowID, tabID) in targetTabs { try? events.closeTab(tabID: tabID, windowID: windowID) }
            if originalExists { try? events.closeTab(tabID: made, windowID: from.id) }
            try? events.raise(windowID: from.id)
            print("시험 탭 정리 완료")
            finished = true
        }
        let deadline = Date().addingTimeInterval(20)
        while !finished && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
    }

    /// --mini-test: 맨 앞 창에 example.com 탭을 만들어 작은 창으로 떼어 내고, 같은 탭인지와 실제 크기를 확인한 뒤 닫는다. Chrome 이 앞으로 온다.
    static func miniTest() {
        let events = ChromeEvents()
        guard let windows = try? events.fetchWindows(), let from = windows.filter({ !$0.minimized }).min(by: { $0.zIndex < $1.zIndex }),
              let tabID = try? events.makeTab(url: "https://example.com/?chromeprotab-mini-test", windowID: from.id) else { return print("시험 탭을 만들지 못함") }
        let place = MiniPlacement(frame: MiniLayout.placement(area: from.frame, existing: [], panelOnLeft: true), area: from.frame, panelOnLeft: true)
        var finished = false
        AppleEventTabSource().makeMiniWindow(tabID: tabID, windowID: from.id, place: place) { created in
            let after = (try? events.fetchWindows()) ?? []
            if let created, let window = after.first(where: { $0.id == created }) {
                print("새 창으로 분리됨=\(created != from.id) 같은 탭=\(window.tabs.map(\.id) == [tabID]) 요청=\(place.frame) 실제=\(window.frame)")
            } else {
                print("분리 실패. 탭이 원래 창에 남음=\(after.first { $0.id == from.id }?.tabs.contains { $0.id == tabID } ?? false)")
            }
            if let owner = after.first(where: { $0.tabs.contains { $0.id == tabID } }) { try? events.closeTab(tabID: tabID, windowID: owner.id) }
            if let original = from.activeTab { try? events.activate(tabID: original.id, windowID: from.id) }
            finished = true
        }
        let deadline = Date().addingTimeInterval(15)
        while !finished && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
    }

    /// --make-tab-test: 맨 뒤 창에 example.com 탭을 만들어 활성 탭이 되는지 보고 닫는다.
    static func makeTabTest() {
        let events = ChromeEvents()
        do {
            guard let target = try events.fetchWindows().filter({ !$0.minimized }).max(by: { $0.zIndex < $1.zIndex }) else { return print("창 없음") }
            let tabID = try events.makeTab(url: "https://example.com/?chromeprotab-test", windowID: target.id)
            let after = try events.fetchWindows().first { $0.id == target.id }
            let active = after?.activeTab
            print("만든 탭=\(tabID ?? "?") 탭 수 \(target.tabs.count)→\(after?.tabs.count ?? -1) 활성 탭이 새 탭=\(active?.id == tabID) 주소 일치=\(active?.url.hasPrefix("https://example.com/") == true)")
            if let tabID { try events.closeTab(tabID: tabID, windowID: target.id) }
            print("닫은 뒤 탭 수 \((try events.fetchWindows().first { $0.id == target.id })?.tabs.count ?? -1)")
        } catch {
            print("실패: \(error)")
        }
    }

    /// --bounds-test: 뒤에 있는 창을 1px 옮겼다 되돌려, 요청한 프레임이 그대로 적용되는지 본다.
    static func boundsTest() {
        let events = ChromeEvents()
        do {
            let windows = try events.fetchWindows().filter { !$0.minimized }
            let front = windows.min { $0.zIndex < $1.zIndex }?.id
            guard let target = windows.first(where: { $0.id != front }) ?? windows.first else {
                print("창 없음")
                return
            }
            let original = target.frame
            let shifted = WindowFrame(left: original.left + 1, top: original.top, right: original.right + 1, bottom: original.bottom)
            let started = Date()
            try events.setFrame(shifted, windowID: target.id)
            let afterShift = try events.frame(windowID: target.id)
            try events.setFrame(original, windowID: target.id)
            let afterRestore = try events.frame(windowID: target.id)
            print("창 \(target.id): 요청=\(shifted) 적용=\(afterShift.map { "\($0)" } ?? "?") 일치=\(afterShift == shifted)")
            print("복원: 일치=\(afterRestore == original) (\(Int(Date().timeIntervalSince(started) * 1000))ms, Apple Event 4회)")
        } catch {
            print("실패: \(error)")
        }
    }

    /// --watch: 주기 폴링 없이 창 이벤트만으로 갱신되는지, 얼마나 걸리는지 잰다.
    /// 뒤에 있는 창의 활성 탭을 잠깐 바꿨다가 되돌린다.
    static func watch() {
        let source = AppleEventTabSource()
        let observer = ChromeObserver()
        var stimulusAt: Date?
        var expectedIndex: Int?
        var targetID: String?
        var latest = SourceSnapshot()

        source.onUpdate = { snapshot in
            latest = snapshot
            guard let targetID, let window = snapshot.windows.first(where: { $0.id == targetID }) else { return }
            if let at = stimulusAt, window.activeTabIndex == expectedIndex {
                print("  반영됨: 자극 후 \(Int(Date().timeIntervalSince(at) * 1000))ms (활성 탭 인덱스 \(window.activeTabIndex))")
                stimulusAt = nil
            }
        }
        observer.onChange = { source.refresh() }
        observer.attachIfNeeded()
        source.refresh()

        func setActiveIndex(_ index: Int) {
            guard let targetID, let number = Int(targetID) else { return }
            expectedIndex = index
            stimulusAt = Date()
            var error: NSDictionary?
            NSAppleScript(source: "tell application \"Google Chrome\" to set active tab index of (first window whose id is \(number)) to \(index)")?.executeAndReturnError(&error)
            if let error { print("  자극 실패: \(error[NSAppleScript.errorNumber] ?? "?")") }
            print("  (자극 스크립트 실행 자체에 \(Int(Date().timeIntervalSince(stimulusAt ?? Date()) * 1000))ms)")
        }

        var original = 0
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            let front = latest.windows.filter { !$0.minimized }.min { $0.zIndex < $1.zIndex }?.id
            guard let target = latest.windows.first(where: { $0.id != front && $0.tabs.count > 1 }) else {
                print("  뒤에 있는 탭 2개 이상의 창이 없어 자극을 건너뜀")
                return
            }
            targetID = target.id
            original = target.activeTabIndex
            print("자극 1: 창 \(target.id) 활성 탭 \(original) → \(original % target.tabs.count + 1)")
            setActiveIndex(original % target.tabs.count + 1)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            guard targetID != nil else { return }
            print("자극 2: 원래 탭 \(original) 으로 복귀")
            setActiveIndex(original)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(5))
    }
}
