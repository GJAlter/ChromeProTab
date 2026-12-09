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
