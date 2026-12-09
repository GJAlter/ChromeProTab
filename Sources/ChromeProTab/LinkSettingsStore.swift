import AppKit
import ChromeProTabCore
import Combine

/// 링크 규칙 설정. 메인 스레드에서만 쓴다. 규칙과 마지막으로 본 프로필 이름만 저장하고, 받은 주소는 저장하지 않는다.
final class LinkSettingsStore: ObservableObject {
    private static let key = "linkSettings"

    @Published var settings: LinkSettings {
        didSet { save() }
    }
    @Published private(set) var isDefaultBrowser = false
    @Published var displayNames: [String: String] = [:] // 프로필 ID → 패널에 보이는 이름(별칭)

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key), let decoded = try? JSONDecoder().decode(LinkSettings.self, from: data) {
            settings = decoded
        } else {
            settings = LinkSettings()
        }
        refreshDefaultBrowserStatus()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    func updateKnownProfiles(_ ids: [String]) {
        guard !ids.isEmpty, ids != settings.knownProfiles else { return }
        settings.knownProfiles = ids
    }

    func name(for id: String) -> String { displayNames[id] ?? id }

    func addRule(pattern: String, profileID: String) {
        if let index = settings.rules.firstIndex(where: { LinkRules.parse($0.pattern).map { "\($0.host)\($0.path)" } == LinkRules.parse(pattern).map { "\($0.host)\($0.path)" } }) {
            settings.rules[index].profileID = profileID
        } else {
            settings.rules.append(LinkRule(pattern: pattern, profileID: profileID))
        }
    }

    // MARK: - 기본 브라우저

    private static let previousBrowserKey = "previousDefaultBrowser" // 이 앱으로 바꾸기 전의 기본 브라우저 경로

    private var currentHandler: URL? { URL(string: "https://example.com").flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) } }

    func refreshDefaultBrowserStatus() {
        isDefaultBrowser = currentHandler.flatMap { Bundle(url: $0)?.bundleIdentifier } == Bundle.main.bundleIdentifier
    }

    /// 되돌릴 브라우저. 이 앱으로 바꾸기 전 기본 브라우저가 남아 있으면 그것, 없으면 Chrome.
    var revertTarget: (url: URL, name: String)? {
        if let path = UserDefaults.standard.string(forKey: Self.previousBrowserKey), FileManager.default.fileExists(atPath: path) {
            let url = URL(fileURLWithPath: path)
            return (url, FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: ""))
        }
        return ChromeLauncher.chromeURL.map { ($0, "Chrome") }
    }

    /// 시스템이 확인 창을 띄운다. 사용자가 누를 때만 부른다.
    func setDefaultBrowser(toSelf: Bool) {
        let target: URL
        if toSelf {
            if let current = currentHandler, Bundle(url: current)?.bundleIdentifier != Bundle.main.bundleIdentifier {
                UserDefaults.standard.set(current.path, forKey: Self.previousBrowserKey)
            }
            target = Bundle.main.bundleURL
        } else {
            guard let revert = revertTarget else { return }
            target = revert.url
        }
        NSWorkspace.shared.setDefaultApplication(at: target, toOpenURLsWithScheme: "http") { _ in
            NSWorkspace.shared.setDefaultApplication(at: target, toOpenURLsWithScheme: "https") { _ in
                DispatchQueue.main.async { self.refreshDefaultBrowserStatus() }
            }
        }
    }
}
