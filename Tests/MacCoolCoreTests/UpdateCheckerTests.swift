import Foundation
import Testing
@testable import MacCoolCore

/// Stands in for GitHub.
private actor FakeReleases {
    var tag: String?
    private(set) var requests = 0

    init(_ tag: String?) { self.tag = tag }

    func publish(_ tag: String?) { self.tag = tag }

    func answer() throws -> Data {
        requests += 1
        guard let tag else { throw URLError(.notConnectedToInternet) }
        return Data(#"{"tag_name":"\#(tag)","name":"맥쿨","draft":false}"#.utf8)
    }
}

@MainActor
@Suite struct UpdateCheckerTests {
    private let defaults: UserDefaults = {
        let name = "com.maccool.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }()

    private func checker(_ current: String?, _ releases: FakeReleases) -> UpdateChecker {
        UpdateChecker(current: current, defaults: defaults) { try await releases.answer() }
    }

    @Test func comparesVersionsByNumber() {
        #expect(AppVersion("1.10")! > AppVersion("1.9")!)
        #expect(AppVersion("2.0")! > AppVersion("1.99.9")!)
        #expect(AppVersion("1.1.1")! > AppVersion("1.1")!)
        #expect(AppVersion("v1.2")! == AppVersion("1.2.0")!)
        #expect(AppVersion("v1.2")!.description == "1.2")
        for text in ["", "v", "1.", "1.x", "1.2-beta", "latest"] { #expect(AppVersion(text) == nil) }
    }

    @Test func announcesOnlyNewerVersions() async {
        for (tag, expected) in [("v1.1", nil), ("v1.2", nil), ("v1.3", "1.3"), ("v1.10", "1.10")] as [(String, String?)] {
            let checker = checker("1.2", FakeReleases(tag))
            #expect(checker.announced == nil, "not checked yet")
            await checker.check()
            #expect(checker.announced?.description == expected)
            #expect(!checker.lastCheckFailed && !checker.isChecking)
        }
    }

    @Test func staysQuietWithoutAUsableAnswerOrVersion() async {
        let offline = checker("1.2", FakeReleases(nil))
        await offline.check()
        #expect(offline.announced == nil && offline.lastCheckFailed)

        let odd = checker("1.2", FakeReleases("nightly"))
        await odd.check()
        #expect(odd.announced == nil && odd.lastCheckFailed)

        let unknown = checker(nil, FakeReleases("v9.0"))
        await unknown.check()
        #expect(unknown.announced == nil)
    }

    @Test func dismissingHidesOnlyThatVersion() async {
        let releases = FakeReleases("v1.3")
        let first = checker("1.2", releases)
        await first.check()
        first.skipAvailable()
        #expect(first.announced == nil)
        #expect(first.available?.description == "1.3", "settings still offer it")

        let reopened = checker("1.2", releases)
        await reopened.check()
        #expect(reopened.announced == nil, "remembered")
        await releases.publish("v1.4")
        await reopened.check()
        #expect(reopened.announced?.description == "1.4")
    }

    @Test func checksOnceADayAndSoonerAfterAFailure() async {
        let releases = FakeReleases(nil)
        let checker = checker("1.2", releases)
        let start = Date()
        await checker.checkIfDue(now: start)
        await checker.checkIfDue(now: start + 3600)
        #expect(await releases.requests == 2, "tried again after failing")

        await releases.publish("v1.3")
        await checker.checkIfDue(now: start + 7200)
        #expect(checker.announced != nil)
        await checker.checkIfDue(now: start + 7200 + 23 * 3600)
        #expect(await releases.requests == 3)
        await checker.checkIfDue(now: start + 7200 + 24 * 3600)
        #expect(await releases.requests == 4)

        await releases.publish(nil)
        await checker.check()
        #expect(checker.announced != nil, "a failed check doesn't forget the new version")
    }

    @Test func turnedOffMeansNoRequestsAndNoAnnouncement() async {
        let releases = FakeReleases("v1.3")
        let first = checker("1.2", releases)
        #expect(first.isEnabled)
        await first.check()
        first.isEnabled = false
        #expect(first.announced == nil)

        let reopened = checker("1.2", releases)
        #expect(!reopened.isEnabled, "remembered")
        await reopened.checkIfDue()
        #expect(await releases.requests == 1)
        await reopened.check()
        #expect(reopened.available != nil, "checking by hand still works")
    }
}
