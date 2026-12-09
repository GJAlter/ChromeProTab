import AppKit
import ChromeProTabCore

enum SourceStatus: Equatable {
    case ok
    case chromeNotRunning
    case automationDenied
    case failed(Int)
}

struct SourceSnapshot: Equatable {
    var status: SourceStatus = .ok
    var accessibilityTrusted = true
    var windows: [ChromeWindow] = []
    var profileIDByWindow: [String: String] = [:]
    var profiles: [ChromeProfile] = []
    var incognito: [IncognitoWindow] = []
    var frameSerial = 0 // 이 수집 전에 마지막으로 적용된 setFrames 의 번호
}

protocol TabSource: AnyObject {
    var onUpdate: ((SourceSnapshot) -> Void)? { get set } // 메인 스레드에서 호출
    func refresh()
    func activate(tabID: String, windowID: String)
    func openProfile(_ id: String)
    func raiseWindow(_ id: String)
    func closeTab(tabID: String, windowID: String)
    func snapNewWindows(context: AlignmentEngine.Context, known: Set<String>)
    func setHiddenProfiles(_ ids: Set<String>) // 숨긴 프로필의 창은 수집 직후 버린다
    /// 반환한 번호 이상의 frameSerial 을 가진 스냅샷부터 이 이동이 반영돼 있다.
    @discardableResult func setFrames(_ frames: [String: WindowFrame]) -> Int
}

/// Apple Event 폴링 + 손쉬운 사용 API 로 모든 프로필의 창·탭을 읽는다.
final class AppleEventTabSource: TabSource {
    var onUpdate: ((SourceSnapshot) -> Void)?

    private let queue = DispatchQueue(label: "local.chromeprotab.collector", qos: .userInitiated)
    private let events = ChromeEvents()
    private let snapQueue = DispatchQueue(label: "local.chromeprotab.snap", qos: .userInteractive)
    private var resolver = ProfileResolver()
    private var profiles: [ChromeProfile] = []
    private var lastProfilesLoad = Date.distantPast
    private var last = SourceSnapshot()
    private var refreshPending = false // 메인 스레드 전용
    private var refreshQueued = false // 메인 스레드 전용
    private var issuedFrameSerial = 0 // 메인 스레드 전용
    private var appliedFrameSerial = 0 // collector 큐 전용
    private var lastUnresolved: Set<String> = []
    private var lastResolveAttempt = Date.distantPast
    private let retryInterval: TimeInterval = 4
    private let profilesReloadInterval: TimeInterval = 30
    private var hiddenProfiles: Set<String> = [] // collector 큐 전용
    private var previousWindowIDs: Set<String> = []
    private var nudgedAt: [String: Date] = [:] // 옮겨 본 창. 실패해도 한동안은 다시 옮기지 않는다.
    private let nudgeRetryInterval: TimeInterval = 20
    private var expectedAXWindows = 0
    private var savedMapping: [String: String] = [:]
    // 창 ID 는 Chrome 이 켜져 있는 동안만 유효하므로 Chrome 프로세스 번호와 함께 저장한다. 창 ID 와 프로필 이름만 저장하고 탭 정보는 저장하지 않는다.
    private static let mappingKey = "windowProfileMapping"
    private static let mappingPIDKey = "windowProfileMappingChromePID"

    init() {
        let defaults = UserDefaults.standard
        if let pid = NSRunningApplication.runningApplications(withBundleIdentifier: ChromeEvents.bundleIdentifier).first?.processIdentifier,
           defaults.integer(forKey: Self.mappingPIDKey) == Int(pid), let mapping = defaults.dictionary(forKey: Self.mappingKey) as? [String: String] {
            resolver.seed(mapping)
            savedMapping = mapping
        }
    }

    private func saveMappingIfChanged() {
        let mapping = resolver.profileIDByWindow
        guard mapping != savedMapping, let pid = NSRunningApplication.runningApplications(withBundleIdentifier: ChromeEvents.bundleIdentifier).first?.processIdentifier else { return }
        savedMapping = mapping
        UserDefaults.standard.set(mapping, forKey: Self.mappingKey)
        UserDefaults.standard.set(Int(pid), forKey: Self.mappingPIDKey)
    }

    func refresh() {
        // 수집 중에 들어온 요청은 버리지 않고 끝난 뒤 한 번 더 수집한다.
        guard !refreshPending else {
            refreshQueued = true
            return
        }
        refreshPending = true
        queue.async {
            let snapshot = self.collect()
            DispatchQueue.main.async {
                self.refreshPending = false
                self.onUpdate?(snapshot)
                if self.refreshQueued {
                    self.refreshQueued = false
                    self.refresh()
                }
            }
        }
    }

    func activate(tabID: String, windowID: String) {
        queue.async {
            do {
                try self.events.activate(tabID: tabID, windowID: windowID)
                if NSWorkspace.shared.frontmostApplication?.bundleIdentifier != ChromeEvents.bundleIdentifier { try self.events.bringToFront() }
            } catch {
                NSLog("activate failed: %@", String(describing: error))
            }
            let snapshot = self.collect()
            DispatchQueue.main.async { self.onUpdate?(snapshot) }
        }
    }

    func raiseWindow(_ id: String) {
        queue.async {
            do {
                try self.events.raise(windowID: id)
                if NSWorkspace.shared.frontmostApplication?.bundleIdentifier != ChromeEvents.bundleIdentifier { try self.events.bringToFront() }
            } catch {
                NSLog("raise failed: %@", String(describing: error))
            }
            let snapshot = self.collect()
            DispatchQueue.main.async { self.onUpdate?(snapshot) }
        }
    }

    func openProfile(_ id: String) {
        queue.async {
            guard self.profiles.contains(where: { $0.id == id }) else { return }
            if !ChromeProfilesMenu.open(name: id) { NSLog("open profile failed") }
            Thread.sleep(forTimeInterval: 0.6) // 창이 뜰 시간을 준다. 이후에는 창 생성 알림이 갱신을 부른다.
            let snapshot = self.collect()
            DispatchQueue.main.async { self.onUpdate?(snapshot) }
        }
    }

    func closeTab(tabID: String, windowID: String) {
        queue.async {
            do {
                try self.events.closeTab(tabID: tabID, windowID: windowID)
            } catch {
                NSLog("closeTab failed: %@", String(describing: error))
            }
            let snapshot = self.collect()
            DispatchQueue.main.async { self.onUpdate?(snapshot) }
        }
    }

    /// 새 창은 Chrome 이 정렬된 자리에서 어긋나게 띄운다. 전체 수집을 기다리지 않도록 별도 큐에서 새 창만 바로 제자리에 놓는다.
    func snapNewWindows(context: AlignmentEngine.Context, known: Set<String>) {
        snapQueue.async {
            do {
                for window in try self.events.fetchFrames() where !known.contains(window.id) && window.frame != context.target && AlignmentEngine.isAlignable(window.frame, context: context) {
                    try self.events.setFrame(context.target, windowID: window.id)
                    Trace.log("snap moved \(window.id)")
                }
            } catch {
                NSLog("snap failed: %@", String(describing: error))
            }
            DispatchQueue.main.async { self.refresh() }
        }
    }

    func setHiddenProfiles(_ ids: Set<String>) {
        queue.async {
            self.hiddenProfiles = ids
            let snapshot = self.collect()
            DispatchQueue.main.async { self.onUpdate?(snapshot) }
        }
    }

    @discardableResult func setFrames(_ frames: [String: WindowFrame]) -> Int {
        issuedFrameSerial += 1
        let serial = issuedFrameSerial
        queue.async {
            for (windowID, frame) in frames {
                do {
                    try self.events.setFrame(frame, windowID: windowID)
                    Trace.log("align moved \(windowID)")
                } catch {
                    NSLog("setFrame failed: %@", String(describing: error))
                }
            }
            self.appliedFrameSerial = serial
            let snapshot = self.collect()
            DispatchQueue.main.async { self.onUpdate?(snapshot) }
        }
        return serial
    }

    /// collector 큐에서만 호출한다.
    func collect() -> SourceSnapshot {
        var snapshot = SourceSnapshot(accessibilityTrusted: AXWindows.isTrusted, frameSerial: appliedFrameSerial)
        do {
            let (windows, incognito) = try events.fetchAll()
            snapshot.incognito = incognito
            expectedAXWindows = windows.count + incognito.count
            resolver.prune(keeping: windows)
            if Date().timeIntervalSince(lastProfilesLoad) >= (profiles.isEmpty ? retryInterval : profilesReloadInterval) { reloadProfiles() }
            resolveProfiles(windows)
            identifyByNudge(windows)
            previousWindowIDs = Set(windows.map(\.id))
            nudgedAt = nudgedAt.filter { previousWindowIDs.contains($0.key) }
            saveMappingIfChanged()
            snapshot.windows = windows.filter { window in !(resolver.profileIDByWindow[window.id].map(hiddenProfiles.contains) ?? false) }
            snapshot.profileIDByWindow = resolver.profileIDByWindow
            snapshot.profiles = profiles
        } catch ChromeEventsError.inconsistent {
            return last
        } catch ChromeEventsError.notRunning {
            resolver.prune(keeping: [])
            snapshot.status = .chromeNotRunning
        } catch ChromeEventsError.notPermitted {
            snapshot.status = .automationDenied
        } catch ChromeEventsError.appleEvent(let code) {
            snapshot.status = .failed(code)
        } catch {
            snapshot.status = .failed(0)
        }
        last = snapshot
        return snapshot
    }

    /// AX 창 열거는 Chrome 에 요청을 많이 보내므로, 미확정 창 구성이 그대로면 간격을 두고 다시 시도한다.
    private func resolveProfiles(_ windows: [ChromeWindow]) {
        let unresolved = Set(windows.map(\.id)).subtracting(resolver.profileIDByWindow.keys)
        guard !unresolved.isEmpty else {
            lastUnresolved = []
            return
        }
        guard unresolved != lastUnresolved || Date().timeIntervalSince(lastResolveAttempt) >= retryInterval else { return }
        lastUnresolved = unresolved
        lastResolveAttempt = Date()
        reloadProfiles() // 새 프로필의 창일 수 있다
        resolver.resolve(windows: windows, axWindows: AXWindows.chromeWindows(expected: expectedAXWindows), profiles: profiles)
    }

    /// 제목·주소·위치가 모두 같아(예: 프로필마다 새 탭 창이 겹쳐 있을 때) 프로필을 가릴 수 없는 창을 1px 씩 다르게 옮겼다가 바로 되돌려 AX 창과 짝짓는다.
    /// 방금 생긴 창은 제자리로 옮겨지는 중일 수 있어 다음 수집부터 대상으로 삼는다.
    private func identifyByNudge(_ windows: [ChromeWindow]) {
        guard AXWindows.isTrusted, !profiles.isEmpty else { return }
        let targets = windows.filter { !$0.minimized && resolver.profileIDByWindow[$0.id] == nil && previousWindowIDs.contains($0.id) && (nudgedAt[$0.id].map { Date().timeIntervalSince($0) >= nudgeRetryInterval } ?? true) }
        guard !targets.isEmpty else { return }
        var shifted: [String: WindowFrame] = [:]
        for (offset, window) in targets.enumerated() {
            nudgedAt[window.id] = Date()
            let frame = WindowFrame(left: window.frame.left + offset + 1, top: window.frame.top, right: window.frame.right + offset + 1, bottom: window.frame.bottom)
            if (try? events.setFrame(frame, windowID: window.id)) != nil { shifted[window.id] = frame }
        }
        let axWindows = AXWindows.chromeWindows(expected: expectedAXWindows)
        for window in targets where shifted[window.id] != nil { try? events.setFrame(window.frame, windowID: window.id) }
        resolver.assign(shiftedFrames: shifted, axWindows: axWindows, profiles: profiles)
        Trace.log("nudge \(targets.count) windows, resolved \(targets.filter { resolver.profileIDByWindow[$0.id] != nil }.count)")
    }

    private func reloadProfiles() {
        lastProfilesLoad = Date()
        let names = ChromeProfilesMenu.names()
        guard !names.isEmpty else { return }
        profiles = names.map { ChromeProfile(id: $0, name: $0, expectedDisplayNames: [$0]) }
        resolver.prune(keepingProfiles: Set(names)) // 이름이 바뀐 프로필의 창은 다시 맞춘다
    }
}
