import Foundation
import Testing
@testable import ChromeProTabCore

@Suite struct LinkRulesTests {
    private func url(_ string: String) -> URL { URL(string: string)! }

    @Test func parsesPatternsLoosely() {
        #expect(LinkRules.parse("Example.COM")! == ("example.com", ""))
        #expect(LinkRules.parse("https://*.example.com/")! == ("example.com", ""))
        #expect(LinkRules.parse("user@example.com:8443/Team/?q=1#x")! == ("example.com", "/team/"))
        #expect(LinkRules.parse("example.com.")! == ("example.com", ""))
        #expect(LinkRules.parse("") == nil)
        #expect(LinkRules.parse("   ") == nil)
        #expect(LinkRules.parse("exa mple.com") == nil)
        #expect(LinkRules.parse("/only/path") == nil)
    }

    @Test func hostMatchesOnLabelBoundary() {
        let rules = [LinkRule(pattern: "example.com", profileID: "A")]
        #expect(LinkRules.match(url("https://example.com/x"), rules: rules)?.profileID == "A")
        #expect(LinkRules.match(url("https://a.b.example.com"), rules: rules)?.profileID == "A")
        #expect(LinkRules.match(url("https://EXAMPLE.com:8080/"), rules: rules)?.profileID == "A")
        #expect(LinkRules.match(url("https://user:pw@example.com/"), rules: rules)?.profileID == "A")
        #expect(LinkRules.match(url("https://badexample.com"), rules: rules) == nil)
        #expect(LinkRules.match(url("https://example.com.evil.net"), rules: rules) == nil)
    }

    @Test func pathPrefixMatchesWholeSegments() {
        let rules = [LinkRule(pattern: "github.com/acme", profileID: "Work")]
        #expect(LinkRules.match(url("https://github.com/acme"), rules: rules)?.profileID == "Work")
        #expect(LinkRules.match(url("https://github.com/Acme/repo/pulls"), rules: rules)?.profileID == "Work")
        #expect(LinkRules.match(url("https://github.com/acme-other/repo"), rules: rules) == nil)
        #expect(LinkRules.match(url("https://github.com/"), rules: rules) == nil)
    }

    @Test func mostSpecificRuleWinsRegardlessOfOrder() {
        let rules = [
            LinkRule(pattern: "example.com", profileID: "Personal"),
            LinkRule(pattern: "example.com/team", profileID: "Work"),
            LinkRule(pattern: "docs.example.com", profileID: "Docs"),
        ]
        #expect(LinkRules.match(url("https://example.com/team/page"), rules: rules)?.profileID == "Work")
        #expect(LinkRules.match(url("https://docs.example.com/a"), rules: rules)?.profileID == "Docs")
        #expect(LinkRules.match(url("https://www.example.com/a"), rules: rules)?.profileID == "Personal")
        #expect(LinkRules.match(url("https://example.com/team/page"), rules: rules.reversed())?.profileID == "Work")
    }

    @Test func decideUsesRuleThenFallback() {
        var settings = LinkSettings()
        settings.rules = [LinkRule(pattern: "example.com", profileID: "Work"), LinkRule(pattern: "gone.example.org", profileID: "Deleted")]
        let known: Set<String> = ["Work", "Personal"]
        #expect(LinkRules.decide(url("https://example.com"), settings: settings, frontProfile: "Personal", knownProfiles: known) == .profile("Work"))
        #expect(LinkRules.decide(url("https://other.net"), settings: settings, frontProfile: "Personal", knownProfiles: known) == .profile("Personal"))
        #expect(LinkRules.decide(url("https://other.net"), settings: settings, frontProfile: nil, knownProfiles: known) == .passThrough)
        #expect(LinkRules.decide(url("https://gone.example.org"), settings: settings, frontProfile: "Personal", knownProfiles: known) == .profile("Personal"))
        settings.fallback = .ask
        #expect(LinkRules.decide(url("https://other.net"), settings: settings, frontProfile: "Personal", knownProfiles: known) == .ask)
        settings.fallback = .profile("Personal")
        #expect(LinkRules.decide(url("https://other.net"), settings: settings, frontProfile: "Work", knownProfiles: known) == .profile("Personal"))
        settings.fallback = .profile("Missing")
        #expect(LinkRules.decide(url("https://other.net"), settings: settings, frontProfile: "Work", knownProfiles: known) == .profile("Work"))
    }

    @Test func normalizesForDuplicateCheck() {
        #expect(LinkRules.normalized("HTTPS://Example.COM/a/#top") == LinkRules.normalized("https://example.com/a"))
        #expect(LinkRules.normalized("https://example.com:443/") == LinkRules.normalized("https://example.com"))
        #expect(LinkRules.normalized("https://example.com/a?x=1") != LinkRules.normalized("https://example.com/a?x=2"))
        #expect(LinkRules.normalized("chrome://newtab/") == nil)
    }

    @Test func patternForChooserDropsWWW() {
        #expect(LinkRules.pattern(for: url("https://www.Example.com/path?q")) == "example.com")
        #expect(LinkRules.pattern(for: url("https://docs.example.com")) == "docs.example.com")
    }

    @Test func settingsRoundTripThroughJSON() throws {
        var settings = LinkSettings()
        settings.rules = [LinkRule(pattern: "example.com", profileID: "Work")]
        settings.fallback = .profile("Personal")
        settings.knownProfiles = ["Work", "Personal"]
        let decoded = try JSONDecoder().decode(LinkSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded == settings)
    }
}
