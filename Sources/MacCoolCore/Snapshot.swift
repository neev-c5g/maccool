import Foundation

public struct CoreReading: Identifiable, Equatable, Sendable {
    public enum Kind: Sendable { case efficiency, performance }
    /// macOS's logical CPU number.
    public var id: Int
    public var kind: Kind
    /// 1-based within its kind.
    public var number: Int
    /// 0...1
    public var usage: Double
    public var temperature: Double?
}

public struct SensorReading: Identifiable, Equatable, Sendable {
    public enum Unit: Sendable { case celsius, volt, ampere, watt }
    /// SMC key.
    public var id: String
    public var name: String
    public var value: Double
    public var unit: Unit
}

public struct FanReading: Identifiable, Equatable, Sendable {
    public var id: Int
    public var name: String
    public var rpm: Double
    public var minimum: Double
    public var maximum: Double
    /// Some app, not macOS, sets this fan's speed.
    public var isManual: Bool

    public func rpm(level: Double) -> Double { minimum + min(max(level, 0), 1) * (maximum - minimum) }
    /// Share of top speed, 0...1.
    public var share: Double { maximum > 0 ? min(max(rpm / maximum, 0), 1) : 0 }
}

public struct Snapshot: Sendable {
    public var date: Date
    public var cores: [CoreReading]
    /// Temperatures of CPU sensors that could not be matched to a core (chips without a sensor map).
    public var otherCPUTemperatures: [Double]
    public var gpuUsage: Double?
    public var gpuTemperatures: [SensorReading]
    public var fans: [FanReading]
    public var temperatures: [SensorReading]
    public var electrical: [SensorReading]

    public var cpuUsage: Double {
        cores.isEmpty ? 0 : cores.map(\.usage).reduce(0, +) / Double(cores.count)
    }
    private var cpuTemperatures: [Double] { cores.compactMap(\.temperature) + otherCPUTemperatures }
    public var hottestCPU: Double? { cpuTemperatures.max() }
    public var averageCPU: Double? {
        cpuTemperatures.isEmpty ? nil : cpuTemperatures.reduce(0, +) / Double(cpuTemperatures.count)
    }
    public var hottestGPU: Double? { gpuTemperatures.map(\.value).max() }
}
