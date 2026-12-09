import AppKit
import ApplicationServices

// usage: swift ax-titles.swift <applescript-output.tsv>
// 페이지 제목과 URL은 출력하지 않는다.
let marker = " - Chrome - "
let asRows = (try? String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8))?.split(separator: "\n").map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }.filter { $0.count >= 11 } ?? []

// Chrome 은 창 제목에 계정 이름과 프로필 이름이 같으면 하나만, 다르면 "<계정 이름> (<프로필 이름>)" 을 붙인다.
func profileCandidates() -> [String: Set<String>] {
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Google/Chrome/Local State")
    guard let data = try? Data(contentsOf: url), let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let cache = (root["profile"] as? [String: Any])?["info_cache"] as? [String: [String: Any]] else { return [:] }
    return cache.mapValues { info in
        let local = info["name"] as? String ?? ""
        let usesDefaultName = (info["is_using_default_name"] as? Bool) ?? ((info["is_using_default_name"] as? Int) == 1)
        let gaiaNames = [info["gaia_given_name"] as? String, info["gaia_name"] as? String].compactMap { $0 }.filter { !$0.isEmpty }
        if gaiaNames.isEmpty { return [local] }
        return Set(gaiaNames.map { usesDefaultName || $0.caseInsensitiveCompare(local) == .orderedSame ? $0 : "\($0) (\(local))" })
    }
}

func string(_ e: AXUIElement, _ attr: String) -> String? { var v: CFTypeRef?; AXUIElementCopyAttributeValue(e, attr as CFString, &v); return v as? String }

typealias GetWindow = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
typealias CreateRemote = @convention(c) (CFData) -> Unmanaged<AXUIElement>?
let rtld = UnsafeMutableRawPointer(bitPattern: -2)
let getWindow = dlsym(rtld, "_AXUIElementGetWindow").map { unsafeBitCast($0, to: GetWindow.self) }
let createRemote = dlsym(rtld, "_AXUIElementCreateWithRemoteToken").map { unsafeBitCast($0, to: CreateRemote.self) }

func cgWindowID(_ e: AXUIElement) -> CGWindowID { var id: CGWindowID = 0; _ = getWindow?(e, &id); return id }

// AXWindows 는 현재 Space 의 창만 준다. 다른 Space 의 창은 원격 토큰으로 찾는다.
func allWindows(pid: pid_t) -> [AXUIElement] {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &value)
    var windows = value as? [AXUIElement] ?? []
    print("AXWindows(현재 Space) count:", windows.count)
    var seen = Set(windows.map(cgWindowID))
    guard let createRemote else { print("_AXUIElementCreateWithRemoteToken 없음"); return windows }
    for elementId in UInt64(0)..<1000 {
        var token = Data()
        withUnsafeBytes(of: pid) { token.append(contentsOf: $0) }
        withUnsafeBytes(of: Int32(0)) { token.append(contentsOf: $0) }
        withUnsafeBytes(of: Int32(0x636f636f)) { token.append(contentsOf: $0) }
        withUnsafeBytes(of: elementId) { token.append(contentsOf: $0) }
        guard let e = createRemote(token as CFData)?.takeRetainedValue(), string(e, kAXSubroleAttribute) == (kAXStandardWindowSubrole as String) else { continue }
        if seen.insert(cgWindowID(e)).inserted { windows.append(e) }
    }
    return windows
}

print("AXIsProcessTrusted:", AXIsProcessTrusted())
for r in asRows { print("AS  window id=\(r[0]) index=\(r[10]) mode=\(r[1]) tabs=\(r[2]) activeTabId=\(r[4]) minimized=\(r[5]) bounds=\(r[6])") }
guard let chrome = NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.Chrome").first else { print("Chrome is not running"); exit(0) }
let candidates = profileCandidates()
let started = Date()
let windows = allWindows(pid: chrome.processIdentifier)
print("AX 창 \(windows.count)개, 열거 \(Int(Date().timeIntervalSince(started) * 1000))ms")
for w in windows {
    var pos: CFTypeRef?, size: CFTypeRef?, fs: CFTypeRef?
    AXUIElementCopyAttributeValue(w, kAXPositionAttribute as CFString, &pos)
    AXUIElementCopyAttributeValue(w, kAXSizeAttribute as CFString, &size)
    AXUIElementCopyAttributeValue(w, "AXFullScreen" as CFString, &fs)
    var p = CGPoint.zero, s = CGSize.zero
    if let pos { AXValueGetValue(pos as! AXValue, .cgPoint, &p) }
    if let size { AXValueGetValue(size as! AXValue, .cgSize, &s) }
    let title = string(w, kAXTitleAttribute) ?? ""
    let document = string(w, kAXDocumentAttribute)
    let range = title.range(of: marker, options: .backwards)
    let displayName = range.map { String(title[$0.upperBound...]) }
    let tabTitle = range.map { String(title[..<$0.lowerBound]) } ?? title
    let profiles = candidates.filter { displayName != nil && $0.value.contains(displayName!) }.map(\.key).sorted()
    let frame = "\(Int(p.x)),\(Int(p.y)),\(Int(p.x + s.width)),\(Int(p.y + s.height))"
    let byTitle = asRows.filter { $0[8] == tabTitle }.map { $0[0] }
    let byAll = asRows.filter { $0[8] == tabTitle && $0[6] == frame && (document == nil || $0[9] == document) }.map { $0[0] }
    print("AX  cgWindowID=\(cgWindowID(w)) frame=\(frame) fullscreen=\(fs as? Bool ?? false) hasMarker=\(range != nil) profile=\(profiles) hasAXDocument=\(document != nil) AS일치(제목)=\(byTitle) AS일치(제목+프레임+URL)=\(byAll)")
}
