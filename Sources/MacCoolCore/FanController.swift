import Foundation

/// How strongly the fans react. Temperatures are in °C.
public struct CurveSettings: Codable, Equatable, Sendable {
    /// Fans start here…
    public var startTemperature: Double
    /// …and reach full speed here.
    public var fullTemperature: Double
    /// Fan level (0...1) at 100% usage, before the temperature has risen. 0 ignores usage.
    public var usageStrength: Double

    public init(startTemperature: Double, fullTemperature: Double, usageStrength: Double) {
        self.startTemperature = startTemperature
        self.fullTemperature = fullTemperature
        self.usageStrength = usageStrength
    }

    public static let startRange = 40.0...80.0
    public static let fullRange = 60.0...95.0
    public static let minimumSpan = 10.0

    /// The same settings with every value in range and the two temperatures far enough apart.
    public var normalized: CurveSettings {
        func clamp(_ value: Double, _ range: ClosedRange<Double>) -> Double {
            min(max(value, range.lowerBound), range.upperBound)
        }
        let start = clamp(startTemperature, Self.startRange)
        let full = max(clamp(fullTemperature, Self.fullRange), start + Self.minimumSpan)
        return CurveSettings(startTemperature: start, fullTemperature: full, usageStrength: clamp(usageStrength, 0...1))
    }

    public func level(temperature: Double) -> Double {
        min(max((temperature - startTemperature) / (fullTemperature - startTemperature), 0), 1)
    }

    /// Usage below this share is everyday work and does not start the fans.
    public static let usageFloor = 0.35

    public func level(usage: Double) -> Double {
        min(max((usage - Self.usageFloor) / (1 - Self.usageFloor), 0), 1) * usageStrength
    }
}

public enum FanProfile: String, Codable, CaseIterable, Sendable {
    case quiet, balanced, cool, custom

    /// nil for `custom`, whose values the user sets.
    public var settings: CurveSettings? {
        switch self {
        case .quiet: return CurveSettings(startTemperature: 65, fullTemperature: 95, usageStrength: 0.3)
        case .balanced: return CurveSettings(startTemperature: 55, fullTemperature: 85, usageStrength: 0.5)
        case .cool: return CurveSettings(startTemperature: 45, fullTemperature: 75, usageStrength: 0.75)
        case .custom: return nil
        }
    }
}

/// Decides one fan's level from temperature and usage. Pure state machine: no I/O, no clock.
public struct FanController {
    /// Which part of the chip a fan follows.
    public enum Source: Sendable { case cpu, gpu, both }

    /// With two fans, the first (left) is the CPU fan and the second (right) the GPU fan.
    public static func source(fan: Int, of count: Int) -> Source {
        count == 2 ? (fan == 0 ? .cpu : .gpu) : .both
    }

    public struct Input {
        /// Average over all cores.
        public var cpuTemperature: Double?
        public var gpuTemperature: Double?
        /// The single hottest core, CPU or GPU. Only the overheating guard uses it, because an
        /// average can hide one core that is far too hot.
        public var peakTemperature: Double?
        /// 0...1
        public var cpuUsage: Double
        public var gpuUsage: Double
        /// Seconds since the previous step.
        public var elapsed: Double

        public init(
            cpuTemperature: Double?, gpuTemperature: Double?, peakTemperature: Double?,
            cpuUsage: Double, gpuUsage: Double, elapsed: Double
        ) {
            self.cpuTemperature = cpuTemperature
            self.gpuTemperature = gpuTemperature
            self.peakTemperature = peakTemperature
            self.cpuUsage = cpuUsage
            self.gpuUsage = gpuUsage
            self.elapsed = elapsed
        }
    }

    public enum Reason: Equatable, Sendable {
        case cpuTemperature, gpuTemperature, cpuUsage, gpuUsage
        /// Demand is gone; the fans are slowing down.
        case coolingDown
        case overheating
        /// Cool enough to leave the fans to macOS.
        case idle
        case noSensor
    }

    public struct Output: Equatable, Sendable {
        /// 0 is the fan's minimum speed, 1 its maximum.
        public var level: Double
        /// False: leave the fans to macOS, which may stop them entirely.
        public var engaged: Bool
        public var reason: Reason

        public init(level: Double, engaged: Bool, reason: Reason) {
            self.level = level
            self.engaged = engaged
            self.reason = reason
        }
    }

    public static let overheatTemperature = 95.0
    private static let overheatRelease = 88.0

    private static let riseRate = 0.12  // per second
    private static let fallRate = 0.03
    private static let fallMargin = 0.04
    private static let fallDelay = 6.0
    private static let releaseMargin = 4.0
    private static let releaseDelay = 15.0

    public let source: Source
    private var cpuTemperature: Double?
    private var gpuTemperature: Double?
    private var cpuUsage = 0.0
    private var gpuUsage = 0.0
    private var level = 0.0
    private var engaged = false
    private var overheating = false
    private var secondsBelow = 0.0
    private var secondsIdle = 0.0

    public init(source: Source = .both) { self.source = source }

    public mutating func step(_ input: Input, settings rawSettings: CurveSettings) -> Output {
        let settings = rawSettings.normalized
        let elapsed = min(max(input.elapsed, 0), 5)

        guard let hottest = [input.cpuTemperature, input.gpuTemperature, input.peakTemperature].compactMap({ $0 }).max() else {
            self = FanController(source: source)
            return Output(level: 0, engaged: false, reason: .noSensor)
        }

        // Temperature follows rises quickly and falls slowly; usage ignores short bursts.
        cpuTemperature = Self.smooth(cpuTemperature, input.cpuTemperature, elapsed, rise: 2, fall: 6)
        gpuTemperature = Self.smooth(gpuTemperature, input.gpuTemperature, elapsed, rise: 2, fall: 6)
        cpuUsage = Self.smooth(cpuUsage, input.cpuUsage, elapsed, rise: 6, fall: 6) ?? 0
        gpuUsage = Self.smooth(gpuUsage, input.gpuUsage, elapsed, rise: 6, fall: 6) ?? 0

        if hottest >= Self.overheatTemperature { overheating = true }
        if hottest < Self.overheatRelease { overheating = false }
        if overheating {
            level = 1
            engaged = true
            secondsBelow = 0
            secondsIdle = 0
            return Output(level: 1, engaged: true, reason: .overheating)
        }

        // A fan whose own sensor is missing follows the other part of the chip as well.
        let followsCPU = source != .gpu || gpuTemperature == nil
        let followsGPU = source != .cpu || cpuTemperature == nil
        var demands: [(Double, Reason)] = []
        if followsCPU {
            demands.append((cpuTemperature.map(settings.level(temperature:)) ?? 0, .cpuTemperature))
            demands.append((settings.level(usage: cpuUsage), .cpuUsage))
        }
        if followsGPU {
            demands.append((gpuTemperature.map(settings.level(temperature:)) ?? 0, .gpuTemperature))
            demands.append((settings.level(usage: gpuUsage), .gpuUsage))
        }
        let strongest = demands.max { $0.0 < $1.0 }!
        let target = strongest.0

        if target > level {
            level = min(target, level + Self.riseRate * elapsed)
            secondsBelow = 0
        } else if target < level - Self.fallMargin || target == 0 {
            secondsBelow += elapsed
            if secondsBelow >= Self.fallDelay { level = max(target, level - Self.fallRate * elapsed) }
        } else {
            secondsBelow = 0
        }

        // Taking over and letting go use different thresholds so the fans don't flip between
        // manual and macOS control when the temperature hovers around the start point.
        if target > 0.02 { engaged = true }
        let warmest = max(followsCPU ? cpuTemperature ?? 0 : 0, followsGPU ? gpuTemperature ?? 0 : 0)
        if level == 0, target == 0, warmest < settings.startTemperature - Self.releaseMargin {
            secondsIdle += elapsed
            if secondsIdle >= Self.releaseDelay { engaged = false }
        } else {
            secondsIdle = 0
        }

        guard engaged else { return Output(level: 0, engaged: false, reason: .idle) }
        return Output(level: level, engaged: true, reason: target < level - Self.fallMargin || target == 0 ? .coolingDown : strongest.1)
    }

    private static func smooth(_ old: Double?, _ new: Double?, _ elapsed: Double, rise: Double, fall: Double) -> Double? {
        guard let new else { return nil }
        guard let old else { return new }
        return old + (new - old) * (1 - exp(-elapsed / (new > old ? rise : fall)))
    }
}
