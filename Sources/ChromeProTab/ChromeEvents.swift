import AppKit
import ChromeProTabCore

enum ChromeEventsError: Error, Equatable {
    case notRunning
    case notPermitted
    case inconsistent // 조회 도중 창·탭 구성이 바뀜. 다음 주기에 다시 읽는다.
    case appleEvent(Int)
}

/// Chrome 에 Apple Event 를 직접 보낸다. 스크립트 소스를 조립하지 않으므로 탭 제목·URL 이 실행 경로에 섞이지 않는다.
struct ChromeEvents {
    static let bundleIdentifier = "com.google.Chrome"

    private let target = NSAppleEventDescriptor(bundleIdentifier: ChromeEvents.bundleIdentifier)

    func fetchWindows() throws -> [ChromeWindow] { try fetchAll().windows }

    /// 시크릿 창은 탭 개수만 남기고 제목과 주소는 읽자마자 버린다.
    func fetchAll() throws -> (windows: [ChromeWindow], incognito: [IncognitoWindow]) {
        let windows = every("cwin")
        let ids = try list(property("ID  ", of: windows))
        let modes = try list(property("mode", of: windows))
        let bounds = try list(property("pbnd", of: windows))
        let zIndexes = try list(property("pidx", of: windows))
        let minimized = try list(property("pmnd", of: windows))
        let activeIndexes = try list(property("acTI", of: windows))
        let tabs = every("CrTb", of: windows)
        let tabIDs = try list(property("ID  ", of: tabs))
        let titles = try list(property("pnam", of: tabs))
        let urls = try list(property("URL ", of: tabs))

        let count = ids.count
        guard [modes, bounds, zIndexes, minimized, activeIndexes, tabIDs, titles, urls].allSatisfy({ $0.count == count }) else { throw ChromeEventsError.inconsistent }

        var result: [ChromeWindow] = []
        var incognito: [IncognitoWindow] = []
        for i in 0..<count {
            guard modes[i].stringValue == "normal" else {
                if modes[i].stringValue == "incognito", let id = ids[i].stringValue {
                    incognito.append(IncognitoWindow(id: id, zIndex: Int(zIndexes[i].int32Value), minimized: minimized[i].booleanValue, tabCount: tabIDs[i].numberOfItems))
                }
                continue
            }
            let windowTabIDs = items(tabIDs[i]), windowTitles = items(titles[i]), windowURLs = items(urls[i])
            guard windowTabIDs.count == windowTitles.count, windowTabIDs.count == windowURLs.count, let id = ids[i].stringValue, let frame = frame(bounds[i]) else { throw ChromeEventsError.inconsistent }
            let windowTabs = windowTabIDs.indices.map { ChromeTab(id: windowTabIDs[$0].stringValue ?? "", title: windowTitles[$0].stringValue ?? "", url: windowURLs[$0].stringValue ?? "") }
            result.append(ChromeWindow(id: id, zIndex: Int(zIndexes[i].int32Value), frame: frame, minimized: minimized[i].booleanValue, activeTabIndex: Int(activeIndexes[i].int32Value), tabs: windowTabs))
        }
        return (result, incognito)
    }

    /// 탭을 바꾸지 않고 창만 앞으로 가져온다.
    func raise(windowID: String) throws {
        guard let windowNumber = Int32(windowID) else { throw ChromeEventsError.inconsistent }
        let window = specifier(want: "cwin", form: "ID  ", selector: .init(int32: windowNumber), from: nil)
        if try get(property("pmnd", of: window)).booleanValue { try set(property("pmnd", of: window), to: .init(boolean: false)) }
        try set(property("pidx", of: window), to: .init(int32: 1))
    }

    /// 최소화되지 않은 일반 창의 ID 와 프레임만 빠르게 읽는다. 새 창을 곧바로 제자리에 놓을 때 쓴다.
    func fetchFrames() throws -> [(id: String, frame: WindowFrame)] {
        let windows = every("cwin")
        let ids = try list(property("ID  ", of: windows))
        let modes = try list(property("mode", of: windows))
        let bounds = try list(property("pbnd", of: windows))
        let minimized = try list(property("pmnd", of: windows))
        guard modes.count == ids.count, bounds.count == ids.count, minimized.count == ids.count else { throw ChromeEventsError.inconsistent }
        return ids.indices.compactMap { index in
            guard modes[index].stringValue == "normal", !minimized[index].booleanValue, let id = ids[index].stringValue, let frame = frame(bounds[index]) else { return nil }
            return (id, frame)
        }
    }

    func activate(tabID: String, windowID: String) throws {
        guard let windowNumber = Int32(windowID) else { throw ChromeEventsError.inconsistent }
        let window = specifier(want: "cwin", form: "ID  ", selector: .init(int32: windowNumber), from: nil)
        let tabIDs = try list(property("ID  ", of: every("CrTb", of: window))).map(\.stringValue)
        guard let index = tabIDs.firstIndex(of: tabID) else { throw ChromeEventsError.inconsistent }
        try set(property("acTI", of: window), to: .init(int32: Int32(index + 1)))
        if try get(property("pmnd", of: window)).booleanValue { try set(property("pmnd", of: window), to: .init(boolean: false)) }
        try set(property("pidx", of: window), to: .init(int32: 1))
    }

    /// 창 끝에 새 탭을 만들고 그 탭의 ID 를 돌려준다. 주소는 데이터로만 넘긴다.
    @discardableResult func makeTab(url: String, windowID: String) throws -> String? {
        guard let windowNumber = Int32(windowID) else { throw ChromeEventsError.inconsistent }
        let window = specifier(want: "cwin", form: "ID  ", selector: .init(int32: windowNumber), from: nil)
        let location = NSAppleEventDescriptor.record()
        location.setDescriptor(every("CrTb", of: window), forKeyword: code("kobj"))
        location.setDescriptor(.init(enumCode: code("end ")), forKeyword: code("kpos"))
        let properties = NSAppleEventDescriptor.record()
        properties.setDescriptor(.init(string: url), forKeyword: code("URL "))
        let request = event(eventClass: "core", eventID: "crel")
        request.setParam(.init(typeCode: code("CrTb")), forKeyword: code("kocl"))
        request.setParam(location.coerce(toDescriptorType: code("insl")) ?? location, forKeyword: code("insh"))
        request.setParam(properties, forKeyword: code("prdt"))
        let created = try send(request)
        return try? get(property("ID  ", of: created)).stringValue
    }

    /// 창의 활성 탭 주소를 바꾼다. 프로필을 새로 열었을 때 그 창의 빈 탭을 쓰려고 둔다.
    func setActiveTabURL(_ url: String, windowID: String) throws {
        guard let windowNumber = Int32(windowID) else { throw ChromeEventsError.inconsistent }
        let window = specifier(want: "cwin", form: "ID  ", selector: .init(int32: windowNumber), from: nil)
        try set(property("URL ", of: property("acTa", of: window)), to: .init(string: url))
    }

    func closeTab(tabID: String, windowID: String) throws {
        guard let windowNumber = Int32(windowID), let tabNumber = Int32(tabID) else { throw ChromeEventsError.inconsistent }
        let window = specifier(want: "cwin", form: "ID  ", selector: .init(int32: windowNumber), from: nil)
        let request = event(eventClass: "core", eventID: "clos")
        request.setParam(specifier(want: "CrTb", form: "ID  ", selector: .init(int32: tabNumber), from: window), forKeyword: code("----"))
        _ = try send(request)
    }

    func setFrame(_ frame: WindowFrame, windowID: String) throws {
        guard let windowNumber = Int32(windowID) else { throw ChromeEventsError.inconsistent }
        let window = specifier(want: "cwin", form: "ID  ", selector: .init(int32: windowNumber), from: nil)
        let values = [frame.top, frame.left, frame.bottom, frame.right].map { Int16(clamping: $0) }
        let data = values.withUnsafeBufferPointer { Data(buffer: $0) }
        guard let rectangle = NSAppleEventDescriptor(descriptorType: code("qdrt"), data: data) else { throw ChromeEventsError.inconsistent }
        try set(property("pbnd", of: window), to: rectangle)
    }

    func frame(windowID: String) throws -> WindowFrame? {
        guard let windowNumber = Int32(windowID) else { throw ChromeEventsError.inconsistent }
        return frame(try get(property("pbnd", of: specifier(want: "cwin", form: "ID  ", selector: .init(int32: windowNumber), from: nil))))
    }

    func bringToFront() throws {
        _ = try send(event(eventClass: "misc", eventID: "actv"))
    }

    // MARK: - Apple Event 조립

    private func code(_ string: String) -> FourCharCode { string.utf8.reduce(0) { ($0 << 8) | FourCharCode($1) } }

    private func specifier(want: String, form: String, selector: NSAppleEventDescriptor, from container: NSAppleEventDescriptor?) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(.init(typeCode: code(want)), forKeyword: code("want"))
        record.setDescriptor(.init(enumCode: code(form)), forKeyword: code("form"))
        record.setDescriptor(selector, forKeyword: code("seld"))
        record.setDescriptor(container ?? .null(), forKeyword: code("from"))
        return record.coerce(toDescriptorType: code("obj ")) ?? record
    }

    private func every(_ elementClass: String, of container: NSAppleEventDescriptor? = nil) -> NSAppleEventDescriptor {
        let all = NSAppleEventDescriptor(descriptorType: code("abso"), data: withUnsafeBytes(of: code("all ")) { Data($0) }) ?? .null()
        return specifier(want: elementClass, form: "indx", selector: all, from: container)
    }

    private func property(_ name: String, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        specifier(want: "prop", form: "prop", selector: .init(typeCode: code(name)), from: container)
    }

    private func event(eventClass: String, eventID: String) -> NSAppleEventDescriptor {
        NSAppleEventDescriptor(eventClass: code(eventClass), eventID: code(eventID), targetDescriptor: target, returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
    }

    private func get(_ object: NSAppleEventDescriptor) throws -> NSAppleEventDescriptor {
        let request = event(eventClass: "core", eventID: "getd")
        request.setParam(object, forKeyword: code("----"))
        return try send(request)
    }

    private func set(_ object: NSAppleEventDescriptor, to value: NSAppleEventDescriptor) throws {
        let request = event(eventClass: "core", eventID: "setd")
        request.setParam(object, forKeyword: code("----"))
        request.setParam(value, forKeyword: code("data"))
        _ = try send(request)
    }

    private func send(_ request: NSAppleEventDescriptor) throws -> NSAppleEventDescriptor {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: ChromeEvents.bundleIdentifier).isEmpty else { throw ChromeEventsError.notRunning }
        let reply: NSAppleEventDescriptor
        do {
            reply = try request.sendEvent(options: [.waitForReply], timeout: 5)
        } catch {
            throw mapped((error as NSError).code)
        }
        if let errorNumber = reply.paramDescriptor(forKeyword: code("errn")), errorNumber.int32Value != 0 { throw mapped(Int(errorNumber.int32Value)) }
        return reply.paramDescriptor(forKeyword: code("----")) ?? .null()
    }

    private func mapped(_ status: Int) -> ChromeEventsError {
        switch status {
        case -1743: return .notPermitted
        case -600, -609: return .notRunning
        case -1719, -1728: return .inconsistent // 그 사이 사라진 창·탭
        default: return .appleEvent(status)
        }
    }

    private func list(_ object: NSAppleEventDescriptor) throws -> [NSAppleEventDescriptor] { items(try get(object)) }

    private func items(_ descriptor: NSAppleEventDescriptor) -> [NSAppleEventDescriptor] {
        guard descriptor.numberOfItems > 0 else { return [] }
        return (1...descriptor.numberOfItems).compactMap { descriptor.atIndex($0) }
    }

    /// QuickDraw 사각형: Int16 네 개 (top, left, bottom, right)
    private func frame(_ descriptor: NSAppleEventDescriptor) -> WindowFrame? {
        let data = descriptor.data
        guard data.count == 8 else { return nil }
        let values = data.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        return WindowFrame(left: Int(values[1]), top: Int(values[0]), right: Int(values[3]), bottom: Int(values[2]))
    }
}
