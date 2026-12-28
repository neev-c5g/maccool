import Foundation

/// One thing the user can choose to show in the menu bar.
public enum MenuBarItem: String, CaseIterable, Sendable {
    case icon, cpuTemperature, cpuUsage, gpuTemperature, gpuUsage
    case firstFanRPM, firstFanShare, secondFanRPM, secondFanShare
    case firstFanGauge, secondFanGauge

    /// nil when this Mac has no such fan.
    public func title(fans: [FanReading]) -> String? {
        func fan(_ index: Int, _ unit: String) -> String? {
            fans.indices.contains(index) ? "\(fans[index].name) 속도 (\(unit))" : nil
        }
        switch self {
        case .icon: return "아이콘"
        case .cpuTemperature: return "CPU 온도"
        case .cpuUsage: return "CPU 사용량"
        case .gpuTemperature: return "GPU 온도"
        case .gpuUsage: return "GPU 사용량"
        case .firstFanRPM: return fan(0, "RPM")
        case .firstFanShare: return fan(0, "%")
        case .secondFanRPM: return fan(1, "RPM")
        case .secondFanShare: return fan(1, "%")
        case .firstFanGauge: return fan(0, "게이지")
        case .secondFanGauge: return fan(1, "게이지")
        }
    }
}

/// A piece of the menu bar text, and the fan gauge drawn right after it.
public struct MenuBarSegment: Equatable, Sendable {
    public var text: String
    /// Fan speed as a share of its maximum, in whole percents.
    public var gauge: Double?
}

/// The chosen menu bar items; stored in user defaults as a comma-separated list.
public struct MenuBarSelection: RawRepresentable, Equatable, Sendable {
    public static let standard = MenuBarSelection([.icon, .cpuTemperature, .gpuTemperature, .firstFanGauge, .secondFanGauge])

    public private(set) var items: Set<MenuBarItem>

    public init(_ items: Set<MenuBarItem>) { self.items = items }

    public init?(rawValue: String) {
        items = Set(rawValue.split(separator: ",").compactMap { MenuBarItem(rawValue: String($0)) })
    }

    public var rawValue: String { MenuBarItem.allCases.filter(items.contains).map(\.rawValue).joined(separator: ",") }

    public subscript(item: MenuBarItem) -> Bool {
        get { items.contains(item) }
        set { if newValue { items.insert(item) } else { items.remove(item) } }
    }

    /// The icon also appears when nothing else would, so the app always stays reachable.
    public func showsIcon(_ snapshot: Snapshot?) -> Bool { self[.icon] || segments(snapshot).isEmpty }

    /// Each fan's gauge follows the chip that fan cools.
    public func segments(_ snapshot: Snapshot?) -> [MenuBarSegment] {
        guard let snapshot else { return [] }
        let fans = snapshot.fans
        func segment(_ label: String, _ values: [(item: MenuBarItem, text: String)], gauge: (item: MenuBarItem, fan: Int)? = nil) -> MenuBarSegment? {
            let shown = values.filter { self[$0.item] }.map(\.text)
            let share = gauge.flatMap { self[$0.item] && fans.indices.contains($0.fan) ? (fans[$0.fan].share * 100).rounded() / 100 : nil }
            return shown.isEmpty && share == nil ? nil : MenuBarSegment(text: ([label] + shown).joined(separator: " "), gauge: share)
        }
        func fan(_ index: Int, _ label: String, _ rpm: MenuBarItem, _ share: MenuBarItem) -> MenuBarSegment? {
            guard fans.indices.contains(index) else { return nil }
            return segment(label, [(rpm, "\(Int(fans[index].rpm.rounded()).formatted())rpm"), (share, Format.percent(fans[index].share))])
        }
        return [
            segment(
                "CPU", [(.cpuTemperature, Format.degrees(snapshot.averageCPU)), (.cpuUsage, Format.percent(snapshot.cpuUsage))],
                gauge: (.firstFanGauge, 0)),
            segment(
                "GPU", [(.gpuTemperature, Format.degrees(snapshot.hottestGPU)), (.gpuUsage, Format.percent(snapshot.gpuUsage))],
                gauge: (.secondFanGauge, 1)),
            fan(0, fans.count > 1 ? "CPU팬" : "팬", .firstFanRPM, .firstFanShare),
            fan(1, "GPU팬", .secondFanRPM, .secondFanShare),
        ].compactMap { $0 }
    }

    /// The same content in words, for VoiceOver.
    public func text(_ snapshot: Snapshot?) -> String {
        segments(snapshot)
            .map { segment in segment.text + (segment.gauge.map { " 팬 \(Format.percent($0))" } ?? "") }
            .joined(separator: "  ")
    }
}

/// How full a meter is, which decides its colour. Judged on the whole percent shown next to it.
public enum LoadLevel: Sendable {
    case normal, high, full

    public init(_ share: Double) {
        switch (share * 100).rounded() {
        case 90...: self = .full
        case 70...: self = .high
        default: self = .normal
        }
    }
}

public enum Format {
    public static func degrees(_ value: Double?) -> String { value.map { "\(Int($0.rounded()))°" } ?? "–" }
    public static func percent(_ share: Double?) -> String { share.map { "\(Int(($0 * 100).rounded()))%" } ?? "–" }
    public static func rpm(_ value: Double) -> String { "\(Int(value.rounded()).formatted()) RPM" }

    public static func reading(_ sensor: SensorReading) -> String {
        switch sensor.unit {
        case .celsius: return String(format: "%.1f°C", sensor.value)
        case .volt: return String(format: "%.2f V", sensor.value)
        case .ampere: return String(format: "%.2f A", sensor.value)
        case .watt: return String(format: "%.1f W", sensor.value)
        }
    }
}
