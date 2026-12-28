/// Decides when the fans have to be left to macOS because the Mac is going to sleep.
///
/// Plugging in monitors while the lid closes can make macOS announce sleep and then carry on:
/// the screens are back within seconds, but the wake notice was seen to come 25 seconds later.
/// Screens that come on therefore count as awake, unless they go off again before that notice.
public struct SleepState: Sendable {
    public enum Event: Sendable { case willSleep, didWake, screensDidSleep, screensDidWake }

    private enum Phase { case awake, goingToSleep, screensOn }

    private var phase = Phase.awake

    public init() {}

    /// No fan requests for now, so the helper lets the fans go back to macOS.
    public var isAsleep: Bool { phase == .goingToSleep }

    /// Returns true when `isAsleep` changed.
    public mutating func handle(_ event: Event) -> Bool {
        let wasAsleep = isAsleep
        switch (event, phase) {
        case (.willSleep, _): phase = .goingToSleep
        case (.didWake, _): phase = .awake
        case (.screensDidWake, .goingToSleep): phase = .screensOn
        case (.screensDidSleep, .screensOn): phase = .goingToSleep
        // Otherwise the screens only went off or on while the Mac was in use.
        case (.screensDidWake, _), (.screensDidSleep, _): break
        }
        return isAsleep != wasAsleep
    }
}
