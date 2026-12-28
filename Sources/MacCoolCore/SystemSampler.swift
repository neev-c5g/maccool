import Darwin
import Foundation
import IOKit

/// Reads temperatures, usage and fan state. Needs no special privileges.
/// Not thread-safe: use from one queue.
public final class SystemSampler {
    private struct Sensor {
        var key: String
        var name: String
        var unit: SensorReading.Unit
    }

    private let smc: SMC
    private let coreKinds: [Int: CoreReading.Kind]
    private let coreKeys: [CoreReading.Kind: [String]]
    private let otherCPUKeys: [String]
    private let gpuSensors: [Sensor]
    private var previousTicks: [(busy: UInt64, total: UInt64)] = []
    private let gpu: io_service_t

    public let chipName: String

    public init() throws {
        smc = try SMC()
        chipName = Self.sysctlString("machdep.cpu.brand_string") ?? "Mac"
        coreKinds = Self.readCoreKinds()
        gpu = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))

        if chipName.contains("M2") {
            // Per-core sensors of the M2 family, in the order the Stats app numbers them.
            coreKeys = [
                .efficiency: ["Tp1h", "Tp1t", "Tp1p", "Tp1l"],
                .performance: ["Tp01", "Tp05", "Tp09", "Tp0D", "Tp0X", "Tp0b", "Tp0f", "Tp0j"],
            ]
            otherCPUKeys = []
            gpuSensors = ["Tg0f", "Tg0j"].enumerated().map { Sensor(key: $1, name: "GPU \($0 + 1)", unit: .celsius) }
        } else {
            // No sensor map for this chip: use every CPU and GPU die sensor without naming cores.
            let keys = smc.allKeys()
            coreKeys = [:]
            otherCPUKeys = keys.filter { $0.hasPrefix("Tp") }
            gpuSensors = keys.filter { $0.hasPrefix("Tg") }.enumerated().map {
                Sensor(key: $1, name: "GPU \($0 + 1)", unit: .celsius)
            }
        }
        _ = readCores()
    }

    deinit { if gpu != 0 { IOObjectRelease(gpu) } }

    public func sample() -> Snapshot {
        Snapshot(
            date: Date(),
            cores: readCores(),
            otherCPUTemperatures: otherCPUKeys.compactMap(dieTemperature),
            gpuUsage: readGPUUsage(),
            gpuTemperatures: gpuSensors.compactMap { reading($0, using: dieTemperature) },
            fans: readFans(),
            temperatures: Self.temperatureSensors.compactMap { reading($0, using: temperature) },
            electrical: Self.electricalSensors.compactMap { reading($0, using: smc.value) }
        )
    }

    // MARK: SMC

    private static let temperatureSensors = [
        Sensor(key: "TaLP", name: "왼쪽 공기 흐름", unit: .celsius),
        Sensor(key: "TaRF", name: "오른쪽 공기 흐름", unit: .celsius),
        Sensor(key: "TH0x", name: "SSD", unit: .celsius),
        Sensor(key: "TW0P", name: "Wi-Fi", unit: .celsius),
        Sensor(key: "TB1T", name: "배터리 1", unit: .celsius),
        Sensor(key: "TB2T", name: "배터리 2", unit: .celsius),
    ]

    private static let electricalSensors = [
        Sensor(key: "PSTR", name: "시스템 전체", unit: .watt),
        Sensor(key: "PDTR", name: "전원 어댑터", unit: .watt),
        Sensor(key: "PPBR", name: "배터리", unit: .watt),
        Sensor(key: "VD0R", name: "전원 어댑터", unit: .volt),
        Sensor(key: "VP0R", name: "12V 레일", unit: .volt),
        Sensor(key: "ID0R", name: "전원 어댑터", unit: .ampere),
    ]

    private func reading(_ sensor: Sensor, using read: (String) -> Double?) -> SensorReading? {
        read(sensor.key).map { SensorReading(id: sensor.key, name: sensor.name, value: $0, unit: sensor.unit) }
    }

    private func temperature(_ key: String) -> Double? {
        smc.value(key).flatMap { (1...130).contains($0) ? $0 : nil }
    }

    /// Sensors inside the chip. While a core cluster is powered down they report a constant such
    /// as 4.6 or 6.7 instead of a temperature, which would drag the average far below reality.
    private func dieTemperature(_ key: String) -> Double? { smc.value(key).flatMap(Self.plausibleDieTemperature) }

    static func plausibleDieTemperature(_ value: Double) -> Double? { (15...130).contains(value) ? value : nil }

    private func readFans() -> [FanReading] {
        let count = min(Int(smc.value("FNum") ?? 0), 8)
        return (0..<count).compactMap { fan in
            guard let rpm = smc.value("F\(fan)Ac"), let low = smc.value("F\(fan)Mn"), let high = smc.value("F\(fan)Mx")
            else { return nil }
            let name = count == 2 ? ["CPU 팬", "GPU 팬"][fan] : count == 1 ? "팬" : "팬 \(fan + 1)"
            return FanReading(id: fan, name: name, rpm: rpm, minimum: low, maximum: high, isManual: smc.value("F\(fan)Md") == 1)
        }
    }

    // MARK: CPU

    private func readCores() -> [CoreReading] {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS, let info
        else { return [] }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride))
        }

        let ticks = (0..<Int(count)).map { cpu -> (busy: UInt64, total: UInt64) in
            func tick(_ state: Int32) -> UInt64 { UInt64(UInt32(bitPattern: info[cpu * Int(CPU_STATE_MAX) + Int(state)])) }
            let busy = tick(CPU_STATE_USER) + tick(CPU_STATE_SYSTEM) + tick(CPU_STATE_NICE)
            return (busy, busy + tick(CPU_STATE_IDLE))
        }
        let previous = previousTicks.count == ticks.count ? previousTicks : ticks
        previousTicks = ticks

        var seen: [CoreReading.Kind: Int] = [:]
        return ticks.indices.map { cpu in
            // The kernel's 32-bit counters wrap; skip that one sample.
            let total = ticks[cpu].total >= previous[cpu].total ? ticks[cpu].total - previous[cpu].total : 0
            let busy = ticks[cpu].busy >= previous[cpu].busy ? ticks[cpu].busy - previous[cpu].busy : 0
            let kind = coreKinds[cpu] ?? .performance
            let index = seen[kind, default: 0]
            seen[kind] = index + 1
            let keys = coreKeys[kind] ?? []
            return CoreReading(
                id: cpu, kind: kind, number: index + 1,
                usage: total > 0 ? min(Double(busy) / Double(total), 1) : 0,
                temperature: keys.indices.contains(index) ? dieTemperature(keys[index]) : nil
            )
        }
    }

    private static func readCoreKinds() -> [Int: CoreReading.Kind] {
        let cpus = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
        guard cpus != 0 else { return [:] }
        defer { IOObjectRelease(cpus) }
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(cpus, "IODeviceTree", &iterator) == KERN_SUCCESS else { return [:] }
        defer { IOObjectRelease(iterator) }

        var kinds: [Int: CoreReading.Kind] = [:]
        while case let cpu = IOIteratorNext(iterator), cpu != 0 {
            defer { IOObjectRelease(cpu) }
            func property(_ name: String) -> Any? {
                IORegistryEntryCreateCFProperty(cpu, name as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
            }
            guard let id = property("logical-cpu-id") as? Int, let type = property("cluster-type") as? Data else { continue }
            kinds[id] = type.first == UInt8(ascii: "E") ? .efficiency : .performance
        }
        return kinds
    }

    // MARK: GPU

    /// macOS reports usage for the GPU as a whole only, not per core.
    private func readGPUUsage() -> Double? {
        guard gpu != 0,
              let statistics = IORegistryEntryCreateCFProperty(gpu, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
                  .takeRetainedValue() as? [String: Any],
              let percent = statistics["Device Utilization %"] as? Int else { return nil }
        return min(max(Double(percent) / 100, 0), 1)
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 1 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }
}
