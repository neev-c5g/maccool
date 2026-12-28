import Testing
@testable import MacCoolCore

@Suite struct SleepStateTests {
    /// `isAsleep` after each event in turn.
    private func states(_ events: SleepState.Event...) -> [Bool] {
        var state = SleepState()
        return events.map { event in
            let before = state.isAsleep
            let changed = state.handle(event)
            #expect(changed == (state.isAsleep != before))
            return state.isAsleep
        }
    }

    @Test func ordinarySleepLastsUntilTheMacWakes() {
        #expect(states(.willSleep, .screensDidSleep, .didWake, .screensDidWake) == [true, true, false, false])
        #expect(states(.willSleep, .screensDidSleep, .screensDidWake, .didWake) == [true, true, false, false])
    }

    /// Seen on an M2 Pro: lid closed while a hub was bringing up two monitors.
    @Test func monitorsComingOnEndASleepThatNeverHappened() {
        #expect(states(.screensDidSleep, .willSleep, .screensDidWake, .didWake) == [false, true, false, false])
    }

    @Test func screensGoingOffAgainBeforeTheWakeNoticeMeansSleepAfterAll() {
        #expect(states(.willSleep, .screensDidWake, .screensDidSleep, .didWake) == [true, false, true, false])
    }

    @Test func screensAloneNeverPauseTheFans() {
        #expect(states(.screensDidSleep, .screensDidWake, .screensDidSleep) == [false, false, false])
        #expect(states(.willSleep, .didWake, .screensDidSleep) == [true, false, false])
    }

    @Test func canSleepAgainAfterTheScreensCameOn() {
        #expect(states(.willSleep, .screensDidWake, .willSleep, .didWake) == [true, false, true, false])
    }
}
