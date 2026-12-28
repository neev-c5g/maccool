import Foundation
import Testing
@testable import MacCoolCore

private final class FakeSMC: SMCAccess {
    var values: [String: Double] = [
        "FNum": 2,
        "F0Md": 0, "F0Tg": 0, "F0Mn": 1350, "F0Mx": 5349,
        "F1Md": 0, "F1Tg": 0, "F1Mn": 1458, "F1Mx": 5777,
    ]
    var failingKeys: Set<String> = []
    var writes: [String] = []
    /// Simulated clock. Like the real SMC, mode changes take effect `modeDelay` after the write.
    var time = 100.0
    var modeDelay = 0.0
    private var pending: [(at: Double, key: String, value: Double)] = []

    func value(_ key: String) -> Double? {
        for change in pending where change.at <= time { values[change.key] = change.value }
        pending.removeAll { $0.at <= time }
        return values[key]
    }

    func write(_ key: String, _ value: Double) throws {
        writes.append(key)
        if failingKeys.contains(key) { throw SMCError.writeFailed(key, 1) }
        if key.hasSuffix("Md"), modeDelay > 0 { pending.append((time + modeDelay, key, value)) } else { values[key] = value }
    }

    func makeDriver() -> FanDriver { FanDriver(smc: self, now: { self.time }, wait: { self.time += $0 }) }
}

@Suite struct FanDriverTests {
    private let smc = FakeSMC()

    @Test func setsBothFans() throws {
        let driver = smc.makeDriver()
        #expect(try driver.apply(targets: [3000, 3200]) == false)
        #expect(smc.values["F0Md"] == 1 && smc.values["F1Md"] == 1)
        #expect(smc.values["F0Tg"] == 3000 && smc.values["F1Tg"] == 3200)
    }

    @Test func neverLeavesTheFansOwnRange() throws {
        try smc.makeDriver().apply(targets: [0, 99_999])
        #expect(smc.values["F0Tg"] == 1350 && smc.values["F1Tg"] == 5777)
    }

    @Test func rejectsBadRequestsWithoutWriting() {
        let driver = smc.makeDriver()
        #expect(throws: (any Error).self) { try driver.apply(targets: [.nan, 3000]) }
        #expect(throws: (any Error).self) { try driver.apply(targets: [3000]) }
        #expect(smc.writes.isEmpty && !driver.isActive)
    }

    @Test func restoreGivesFansBack() throws {
        let driver = smc.makeDriver()
        try driver.apply(targets: [3000, 3000])
        try driver.restore()
        #expect(smc.values["F0Md"] == 0 && smc.values["F1Md"] == 0 && !driver.isActive)
    }

    @Test func restoreAlsoReleasesFansAnotherAppHeld() throws {
        smc.values["F0Md"] = 1
        smc.values["F1Md"] = 3  // macOS's own state: must stay
        try smc.makeDriver().restore()
        #expect(smc.values["F0Md"] == 0 && smc.values["F1Md"] == 3)
    }

    @Test func restoreWaitsForTheSlowSMC() throws {
        let driver = smc.makeDriver()
        try driver.apply(targets: [3000, 3000])
        smc.modeDelay = 0.6
        let start = smc.time
        try driver.restore()
        #expect(smc.values["F0Md"] == 0 && smc.values["F1Md"] == 0 && !driver.isActive)
        #expect(smc.time - start < 1)
    }

    @Test func watchdogRestoresWhenRequestsStop() throws {
        let driver = smc.makeDriver()
        try driver.apply(targets: [3000, 3000])
        smc.time += FanDriver.watchdogInterval - 1
        driver.checkWatchdog()
        #expect(driver.isActive)
        smc.time += 2
        driver.checkWatchdog()
        #expect(!driver.isActive && smc.values["F0Md"] == 0)
    }

    @Test func halfFailedRequestRestoresEverything() {
        smc.failingKeys = ["F1Tg"]
        let driver = smc.makeDriver()
        #expect(throws: (any Error).self) { try driver.apply(targets: [3000, 3000]) }
        #expect(smc.values["F0Md"] == 0 && smc.values["F1Md"] == 0 && !driver.isActive)
    }

    @Test func failedRestoreStaysActiveSoWatchdogRetries() throws {
        let driver = smc.makeDriver()
        try driver.apply(targets: [3000, 3000])
        smc.failingKeys = ["F0Md"]
        #expect(throws: (any Error).self) { try driver.restore() }
        #expect(driver.isActive)
        smc.failingKeys = []
        smc.time += 60
        driver.checkWatchdog()
        #expect(!driver.isActive && smc.values["F0Md"] == 0)
    }

    @Test func noticesAnotherAppChangingFans() throws {
        let driver = smc.makeDriver()
        try driver.apply(targets: [3000, 3000])
        #expect(try driver.apply(targets: [3100, 3100]) == false)
        smc.values["F1Tg"] = 5777
        #expect(try driver.apply(targets: [3100, 3100]) == true)
    }
}
