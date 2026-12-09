import AppKit
import ChromeProTabCore
import SwiftUI

/// 링크 열기 규칙을 편집하는 설정 창.
final class SettingsWindowController {
    private let store: LinkSettingsStore
    private var window: NSWindow?

    init(store: LinkSettingsStore) {
        self.store = store
    }

    func show() {
        store.refreshDefaultBrowserStatus()
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: LinkSettingsView(store: store)))
            window.title = "ChromeProTab 설정"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 620, height: 560))
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

private struct LinkSettingsView: View {
    @ObservedObject var store: LinkSettingsStore
    @State private var testAddress = ""

    private var profiles: [String] { store.settings.knownProfiles }

    var body: some View {
        Form {
            Section {
                HStack {
                    Image(systemName: store.isDefaultBrowser ? "checkmark.circle.fill" : "exclamationmark.circle")
                        .foregroundStyle(store.isDefaultBrowser ? .green : .orange)
                    Text(store.isDefaultBrowser ? "ChromeProTab이 기본 브라우저입니다." : "아직 기본 브라우저가 아닙니다. 다른 앱의 링크를 받으려면 기본 브라우저로 설정하세요.")
                    Spacer()
                    if store.isDefaultBrowser {
                        Button("기본 브라우저 되돌리기 (\(store.revertTarget?.name ?? "Chrome"))") { store.setDefaultBrowser(toSelf: false) }
                    } else {
                        Button("기본 브라우저로 설정") { store.setDefaultBrowser(toSelf: true) }
                    }
                }
                Text("다른 앱(메신저, 메일, 문서 등)에서 누른 링크에만 적용됩니다. Chrome 안에서 누른 링크는 Chrome이 그대로 엽니다.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("기본 브라우저") }

            Section {
                if profiles.isEmpty {
                    Text("Chrome 프로필을 아직 읽지 못했습니다. 손쉬운 사용 권한을 허용하고 Chrome을 켜면 나타납니다.")
                        .foregroundStyle(.secondary)
                }
                ForEach($store.settings.rules) { $rule in
                    RuleRow(rule: $rule, profiles: profiles, name: store.name(for:)) {
                        let id = rule.id
                        store.settings.rules.removeAll { $0.id == id }
                    }
                }
                Button {
                    store.settings.rules.append(LinkRule(pattern: "", profileID: profiles.first ?? ""))
                } label: { Label("규칙 추가", systemImage: "plus") }
                    .disabled(profiles.isEmpty)
                Text("주소에 `example.com`을 적으면 하위 주소(`docs.example.com` 등)까지 포함합니다. `example.com/team`처럼 경로를 붙이면 그 경로 아래만 해당합니다. 여러 규칙이 맞으면 더 구체적인 규칙이 이깁니다.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("규칙") }

            Section {
                Picker("규칙에 없는 링크", selection: $store.settings.fallback) {
                    Text("맨 앞에 있는 프로필").tag(LinkFallback.frontProfile)
                    Text("매번 묻기").tag(LinkFallback.ask)
                    ForEach(profiles, id: \.self) { id in
                        Text("항상 ‘\(store.name(for: id))’").tag(LinkFallback.profile(id))
                    }
                }
                Toggle("같은 주소가 이미 열려 있으면 그 탭으로 전환", isOn: $store.settings.switchToExistingTab)
                Toggle("⌥를 누른 채 링크를 누르면 프로필 선택 창 띄우기", isOn: $store.settings.optionClickChooser)
            } header: { Text("동작") }

            Section {
                TextField("주소", text: $testAddress, prompt: Text("https://example.com/…"))
                    .labelsHidden()
                    .multilineTextAlignment(.leading)
                    .textFieldStyle(.roundedBorder)
                Text(testResult).font(.callout).foregroundStyle(.secondary)
            } header: { Text("규칙 시험") }
        }
        .formStyle(.grouped)
        .frame(minWidth: 560, minHeight: 480)
    }

    private var testResult: String {
        let trimmed = testAddress.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return "주소를 넣으면 어느 프로필로 열릴지 보여 줍니다." }
        let candidate = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let url = URL(string: candidate), url.host != nil else { return "주소 형식이 올바르지 않습니다." }
        if let rule = LinkRules.match(url, rules: store.settings.rules), profiles.contains(rule.profileID) {
            return "→ ‘\(store.name(for: rule.profileID))’ (규칙: \(rule.pattern))"
        }
        switch store.settings.fallback {
        case .frontProfile: return "→ 규칙 없음: 그때 맨 앞에 있는 프로필"
        case .ask: return "→ 규칙 없음: 프로필 선택 창"
        case .profile(let id): return "→ 규칙 없음: ‘\(store.name(for: id))’"
        }
    }
}

private struct RuleRow: View {
    @Binding var rule: LinkRule
    let profiles: [String]
    let name: (String) -> String
    let onDelete: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                TextField("주소", text: $rule.pattern, prompt: Text("example.com"))
                    .labelsHidden()
                    .multilineTextAlignment(.leading)
                    .textFieldStyle(.roundedBorder)
                if !rule.pattern.isEmpty && LinkRules.parse(rule.pattern) == nil {
                    Text("주소 형식이 올바르지 않습니다").font(.caption).foregroundStyle(.red)
                }
            }
            Image(systemName: "arrow.right").foregroundStyle(.secondary)
            Picker("", selection: $rule.profileID) {
                if !profiles.contains(rule.profileID) { Text("없는 프로필: \(rule.profileID)").tag(rule.profileID) }
                ForEach(profiles, id: \.self) { Text(name($0)).tag($0) }
            }
            .labelsHidden()
            .frame(width: 180)
            Button(role: .destructive, action: onDelete) { Image(systemName: "trash") }
                .buttonStyle(.borderless)
        }
    }
}
