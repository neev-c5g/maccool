import MacCoolCore
import SwiftUI

extension Color {
    static let cpu = Color(light: 0x257DE0, dark: 0x338CED)
    static let gpu = Color(light: 0xF47230, dark: 0xE76624)
    private static let fans = [Color(light: 0x00B894, dark: 0x00A888), Color(light: 0xF2A600, dark: 0xD28E05)]

    /// Marks a new version. Nothing else in the menu bar is blue.
    static let update = cpu

    static func fan(_ index: Int) -> Color { fans[index % fans.count] }

    /// Meters go from blue through amber to red as they fill up.
    static func meter(_ level: LoadLevel) -> Color {
        switch level {
        case .normal: return cpu
        case .high: return Color(light: 0xF2A600, dark: 0xD28E05)
        case .full: return Color(light: 0xD92D20, dark: 0xF04438)
        }
    }

    private init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(
                srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

struct MeterBar: View {
    var value: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(Color.meter(LoadLevel(value))).frame(width: geometry.size.width * min(max(value, 0), 1))
            }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}

/// The main switch: on follows temperature and usage, off is stock macOS behaviour.
struct MasterSwitch: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("맥쿨 팬 조절").font(.headline)
                Label(model.statusText, systemImage: model.statusSymbol)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Toggle("맥쿨 팬 조절", isOn: Binding(get: { model.isOn }, set: { model.setOn($0) }))
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.large)
        }
    }
}

/// Whatever needs the user's attention, each with the one action that fixes it.
struct Notices: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var updates: UpdateChecker

    var body: some View {
        if model.helper == .notInstalled || model.helper == .outdated {
            let isUpdate = model.helper == .outdated
            notice(
                "lock.shield", isUpdate ? "팬 도우미를 업데이트해 주세요" : "처음 한 번, 팬 도우미를 설치해 주세요",
                "팬 속도를 바꾸려면 관리자 권한이 필요합니다. 온도와 사용량은 설치하지 않아도 볼 수 있습니다.",
                button: isUpdate ? "업데이트…" : "설치…", action: { model.installHelper() })
        }
        if model.isHeldByOtherApp, model.helper == .ready {
            notice(
                "lock.fill", "다른 앱이 팬 속도를 고정했습니다", "Stats나 Macs Fan Control의 팬 설정이 켜져 있는지 확인해 주세요.",
                button: "순정으로", action: { model.restoreSystemControl() })
        }
        if model.isContested {
            notice(
                "exclamationmark.triangle.fill", "다른 앱도 팬을 조절하고 있습니다",
                "Stats나 Macs Fan Control의 팬 설정을 자동으로 바꾸거나 종료해 주세요.")
        }
        if let message = model.errorMessage {
            notice("exclamationmark.triangle.fill", "문제가 생겼습니다", message, button: "닫기", action: { model.errorMessage = nil })
        }
        if let version = updates.announced {
            notice(
                "arrow.down.circle.fill", "맥쿨 \(version) 버전이 나왔습니다", "내려받은 다음 맥쿨을 종료하고 덮어쓰면 됩니다.",
                tint: .update, button: "받기…", action: { NSWorkspace.shared.open(AppInfo.download) }, dismiss: updates.skipAvailable)
        }
    }

    private func notice(
        _ symbol: String, _ title: String, _ detail: String, tint: Color = .orange, button: String? = nil,
        action: @escaping () -> Void = {}, dismiss: (() -> Void)? = nil
    ) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(tint).frame(width: 18)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.callout.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let button { Button(button, action: action).controlSize(.small) }
            if let dismiss {
                Button(action: dismiss) { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .help("이 버전은 그만 알리기")
                    .accessibilityLabel("이 버전은 그만 알리기")
            }
        }
        .padding(10)
        .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
    }
}

struct FanRows: View {
    var fans: [FanReading]

    var body: some View {
        if fans.isEmpty { Text("이 맥에는 팬이 없습니다").foregroundStyle(.secondary) }
        ForEach(fans) { fan in
            HStack(spacing: 10) {
                Text(fan.name).frame(width: 66, alignment: .leading)
                MeterBar(value: fan.share)
                Text(fan.rpm < 1 ? "멈춤" : Format.rpm(fan.rpm))
                    .foregroundStyle(.secondary)
                    .frame(width: 72, alignment: .trailing)
                Text(Format.percent(fan.share)).frame(width: 40, alignment: .trailing)
            }
            .monospacedDigit()
            .accessibilityElement(children: .combine)
        }
    }
}

/// Mode, then either the profile or one slider per fan.
struct FanModeControls: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Picker("방식", selection: $model.mode) {
            Text("자동").tag(ControlMode.smart)
            Text("수동").tag(ControlMode.manual)
        }
        .pickerStyle(.segmented)
        .labelsHidden()

        switch model.mode {
        case .smart:
            Picker("세기", selection: $model.profile) {
                ForEach(FanProfile.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        case .manual:
            ForEach(model.snapshot?.fans ?? []) { ManualFanSlider(fan: $0) }
        }
    }
}

private struct ManualFanSlider: View {
    @EnvironmentObject private var model: AppModel
    var fan: FanReading

    var body: some View {
        let level = Binding(get: { model.manualLevel(for: fan.id) }, set: { model.setManualLevel($0, for: fan.id) })
        VStack(spacing: 2) {
            HStack {
                Text(fan.name)
                Spacer()
                Text(Format.rpm(fan.rpm(level: level.wrappedValue))).monospacedDigit().foregroundStyle(.secondary)
                Button { level.wrappedValue = 1 } label: { Image(systemName: "snowflake") }
                    .buttonStyle(.borderless)
                    .help("최대 속도")
                    .accessibilityLabel("\(fan.name) 최대 속도")
            }
            Slider(value: level).accessibilityLabel(fan.name)
        }
    }
}

/// Usage and temperature of the whole CPU or GPU.
struct ChipRow: View {
    var name: String
    var usage: Double?
    var temperature: Double?

    var body: some View {
        HStack(spacing: 10) {
            Text(name).fontWeight(.medium).frame(width: 66, alignment: .leading)
            MeterBar(value: usage ?? 0)
            Text(Format.percent(usage)).foregroundStyle(.secondary).frame(width: 72, alignment: .trailing)
            Text(Format.degrees(temperature)).frame(width: 40, alignment: .trailing)
        }
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }
}

/// Usage and temperature of every core, efficiency cores first.
struct CoreGrid: View {
    var cores: [CoreReading]
    var columns = 2

    var body: some View {
        ForEach([CoreReading.Kind.efficiency, .performance], id: \.self) { kind in
            let group = cores.filter { $0.kind == kind }
            if !group.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text(kind == .efficiency ? "효율 코어" : "성능 코어").font(.caption).foregroundStyle(.secondary)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18), count: columns), spacing: 6) {
                        ForEach(group) { core in
                            HStack(spacing: 6) {
                                Text("\(core.number)").foregroundStyle(.secondary).frame(width: 10)
                                MeterBar(value: core.usage)
                                Text(Format.percent(core.usage)).foregroundStyle(.secondary).frame(width: 38, alignment: .trailing)
                                Text(Format.degrees(core.temperature)).frame(width: 30, alignment: .trailing)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                .font(.callout)
                .monospacedDigit()
            }
        }
    }
}

struct SensorRows: View {
    var sensors: [SensorReading]

    var body: some View {
        ForEach(sensors) { sensor in
            HStack {
                Text(sensor.name)
                Spacer()
                Text(Format.reading(sensor)).monospacedDigit().foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }
}
