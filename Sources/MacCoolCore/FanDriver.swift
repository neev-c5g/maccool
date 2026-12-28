import Foundation

/// The only code that writes to the fans; it runs inside the root helper.
///
/// Whatever a caller asks for, a fan never gets a speed outside its own minimum and maximum,
/// and if the caller stops renewing its request, control goes back to macOS.
public final class FanDriver {
    /// Seconds without a renewed request before control goes back to macOS.
    public static let watchdogInterval: TimeInterval = 8

    /// The SMC applies a mode change late: 0.2–0.6 s was measured on an M2 Pro under load.
    private static let restoreTimeout: TimeInterval = 3
    private static let restoreRetry: TimeInterval = 1
    private static let pollInterval: TimeInterval = 0.02

    private static let manual = 1.0
    private static let automatic = 0.0

    private let smc: SMCAccess
    private let now: () -> TimeInterval
    private let wait: (TimeInterval) -> Void
    private var lastRequest: TimeInterval = 0
    private var lastTargets: [Double]?

    public var isActive: Bool { lastTargets != nil }
    /// Called just before the fans leave, and just after they return to, macOS control.
    public var onActiveChange: ((Bool) -> Void)?

    public init(
        smc: SMCAccess,
        now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        wait: @escaping (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }
    ) {
        self.smc = smc
        self.now = now
        self.wait = wait
    }

    public enum DriverError: LocalizedError {
        case noFans
        case badRequest
        case restoreFailed

        public var errorDescription: String? {
            switch self {
            case .noFans: return "이 맥에서 제어할 수 있는 팬을 찾지 못했습니다."
            case .badRequest: return "팬 속도 요청이 올바르지 않습니다."
            case .restoreFailed: return "팬을 순정 상태로 되돌리지 못했습니다."
            }
        }
    }

    /// Holds each fan at the given RPM until the next call, `restore()`, or the watchdog.
    /// Returns true when something else changed the fans since the previous call.
    @discardableResult
    public func apply(targets: [Double]) throws -> Bool {
        let count = fanCount
        guard count > 0 else { throw DriverError.noFans }
        guard targets.count == count, targets.allSatisfy(\.isFinite) else { throw DriverError.badRequest }

        let clamped = try targets.enumerated().map { fan, rpm -> Double in
            guard let low = smc.value("F\(fan)Mn"), let high = smc.value("F\(fan)Mx"), low > 0, high > low else {
                throw DriverError.noFans
            }
            return min(max(rpm, low), high)
        }

        let overridden = lastTargets.map(wasChangedExternally) ?? false
        if lastTargets == nil { onActiveChange?(true) }
        lastTargets = clamped
        lastRequest = now()

        do {
            for (fan, rpm) in clamped.enumerated() {
                if smc.value("F\(fan)Md") != Self.manual { try smc.write("F\(fan)Md", Self.manual) }
                try smc.write("F\(fan)Tg", rpm)
            }
        } catch {
            try? restore()
            throw error
        }
        return overridden
    }

    /// Gives every fan back to macOS, including fans another app left in manual mode.
    /// Returns once the SMC confirms it, which can take a moment.
    public func restore() throws {
        let deadline = now() + Self.restoreTimeout
        var nextWrite = now()
        // Only leave manual mode; other values are macOS's own and are not ours to change.
        while case let held = (0..<fanCount).filter({ smc.value("F\($0)Md") == Self.manual }), !held.isEmpty {
            guard now() < deadline else { throw DriverError.restoreFailed }
            if now() >= nextWrite {
                for fan in held { try? smc.write("F\(fan)Md", Self.automatic) }
                nextWrite = now() + Self.restoreRetry
            }
            wait(Self.pollInterval)
        }
        if lastTargets != nil {
            lastTargets = nil
            onActiveChange?(false)
        }
    }

    /// Call regularly. Restores macOS control once requests stop; retries if that fails.
    public func checkWatchdog() {
        guard isActive, now() - lastRequest > Self.watchdogInterval else { return }
        try? restore()
    }

    private var fanCount: Int { min(Int(smc.value("FNum") ?? 0), 8) }

    private func wasChangedExternally(since targets: [Double]) -> Bool {
        targets.enumerated().contains { fan, rpm in
            if smc.value("F\(fan)Md") != Self.manual { return true }
            guard let current = smc.value("F\(fan)Tg") else { return false }
            return abs(current - rpm) > 25
        }
    }
}
