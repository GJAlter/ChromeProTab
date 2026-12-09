import AppKit
import ChromeProTabCore

/// 다른 앱에서 누른 링크를 받아 규칙대로 Chrome 프로필에 연다. 메인 스레드에서 쓴다.
final class LinkOpener {
    struct ProfileStyleInfo {
        let id: String
        let name: String
        let color: NSColor
    }

    private let source: AppleEventTabSource
    private let store: LinkSettingsStore
    private let styles: ([String]) -> [ProfileStyleInfo]
    private var chooser: LinkChooser?

    init(source: AppleEventTabSource, store: LinkSettingsStore, styles: @escaping ([String]) -> [ProfileStyleInfo]) {
        self.source = source
        self.store = store
        self.styles = styles
    }

    /// http/https 만 프로필로 보낸다. 파일(html) 등은 Chrome 에 그대로 넘긴다.
    func handle(_ url: URL, optionHeld: Bool) {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            ChromeLauncher.open(url)
            return
        }
        let settings = store.settings
        if optionHeld && settings.optionClickChooser {
            showChooser(for: url)
            return
        }
        source.openLink(url, switchToExisting: settings.switchToExistingTab, decide: { snapshot, front in
            LinkRules.decide(url, settings: settings, frontProfile: front, knownProfiles: Set(snapshot.profiles.map(\.id)))
        }, ask: { [weak self] in
            self?.showChooser(for: url)
        })
    }

    func showChooser(for url: URL) {
        let ids = store.settings.knownProfiles
        guard !ids.isEmpty else {
            ChromeLauncher.open(url) // 프로필을 아직 모르면 고를 수 없으므로 그대로 넘긴다
            return
        }
        chooser?.close()
        let chooser = LinkChooser(url: url, profiles: styles(ids)) { [weak self] choice in
            guard let self else { return }
            self.chooser = nil
            guard let choice else { return } // 사용자가 취소함
            if choice.remember, let pattern = LinkRules.pattern(for: url) { self.store.addRule(pattern: pattern, profileID: choice.profileID) }
            self.source.openLink(url, inProfile: choice.profileID, switchToExisting: self.store.settings.switchToExistingTab)
        }
        self.chooser = chooser
        chooser.show()
    }
}
