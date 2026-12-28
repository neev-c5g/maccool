import MacCoolCore
import ServiceManagement
import SwiftUI

struct MainView: View {
    private enum Page: String, CaseIterable, Identifiable {
        case overview, fans, sensors, settings
        var id: Self { self }

        var title: String {
            switch self {
            case .overview: return "현황"
            case .fans: return "팬 조절"
            case .sensors: return "센서"
            case .settings: return "설정"
            }
        }

        var symbol: String {
            switch self {
            case .overview: return "gauge.with.dots.needle.50percent"
            case .fans: return "fan"
            case .sensors: return "thermometer.medium"
            case .settings: return "gearshape"
            }
        }
    }

    @EnvironmentObject private var model: AppModel
    @State private var page: Page? = .overview

    var body: some View {
        NavigationSplitView {
            List(Page.allCases, selection: $page) { Label($0.title, systemImage: $0.symbol) }
                .navigationSplitViewColumnWidth(170)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if page != .settings {
                        Card { MasterSwitch() }
                        Notices()
                    }
                    switch page ?? .overview {
                    case .overview: OverviewPage()
                    case .fans: FansPage()
                    case .sensors: SensorsPage()
                    case .settings: SettingsPage()
                    }
                }
                .padding(20)
                .frame(maxWidth: 820, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle((page ?? .overview).title)
        }
    }
}

struct Card<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title { Text(title).font(.headline) }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct OverviewPage: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Card("최근 5분") { HistoryCharts(points: model.history, fanNames: model.snapshot?.fans.map(\.name) ?? []) }
        if let snapshot = model.snapshot {
            Card("팬") { FanRows(fans: snapshot.fans) }
            Card(model.chipName) {
                ChipRow(name: "CPU", usage: snapshot.cpuUsage, temperature: snapshot.averageCPU)
                ChipRow(name: "GPU", usage: snapshot.gpuUsage, temperature: snapshot.hottestGPU)
                Divider()
                CoreGrid(cores: snapshot.cores)
            }
        }
    }
}

private struct FansPage: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if let fans = model.snapshot?.fans { Card("지금 속도") { FanRows(fans: fans) } }
        Card("조절 방식") {
            FanModeControls()
            if !model.isOn {
                Text("맥쿨 팬 조절을 켜면 이 설정이 적용됩니다.").font(.callout).foregroundStyle(.secondary)
            }
        }
        if model.mode == .smart {
            Card("온도와 사용량에 따른 팬 속도") {
                if model.snapshot?.fans.count == 2 {
                    Text("CPU 팬(왼쪽)은 CPU의, GPU 팬(오른쪽)은 GPU의 온도와 사용량을 따릅니다.").foregroundStyle(.secondary)
                }
                CurveChart(settings: model.settings, snapshot: model.snapshot)
                slider("팬이 돌기 시작하는 온도", \.startTemperature, CurveSettings.startRange, Format.degrees)
                slider("최대 속도가 되는 온도", \.fullTemperature, CurveSettings.fullRange, Format.degrees)
                slider("사용량 반응", \.usageStrength, 0...1) { $0 == 0 ? "끔" : Format.percent($0) }
                Text("사용량 반응은 온도가 오르기 전에 미리 팬을 돌립니다. 높일수록 일찍, 세게 돕니다. 값을 바꾸면 ‘직접 설정’으로 저장됩니다.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        Text("CPU 온도는 전체 코어의 평균입니다. 다만 코어 하나라도 \(Format.degrees(FanController.overheatTemperature))를 넘으면 어떤 방식이든 모든 팬을 최대 속도로 돌립니다.")
            .font(.callout)
            .foregroundStyle(.secondary)
    }

    private func slider(
        _ title: String, _ value: WritableKeyPath<CurveSettings, Double>, _ range: ClosedRange<Double>,
        _ format: @escaping (Double) -> String
    ) -> some View {
        HStack(spacing: 14) {
            Text(title).frame(width: 160, alignment: .leading)
            Slider(
                value: Binding(get: { model.settings[keyPath: value] }, set: { new in model.updateSettings { $0[keyPath: value] = new } }),
                in: range
            )
            .accessibilityLabel(title)
            Text(format(model.settings[keyPath: value])).monospacedDigit().frame(width: 44, alignment: .trailing)
        }
    }
}

private struct SensorsPage: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if let snapshot = model.snapshot {
            Card("CPU") {
                summary("코어 평균", snapshot.averageCPU)
                summary("가장 뜨거운 코어", snapshot.hottestCPU)
                Divider()
                CoreGrid(cores: snapshot.cores)
            }
            Card("GPU") {
                SensorRows(sensors: snapshot.gpuTemperatures)
                Text("macOS는 GPU 사용량을 코어별로 알려 주지 않아 전체 값만 표시합니다.").font(.callout).foregroundStyle(.secondary)
            }
            Card("그 밖의 온도") { SensorRows(sensors: snapshot.temperatures) }
            Card("전원") { SensorRows(sensors: snapshot.electrical) }
        }
    }

    private func summary(_ title: String, _ value: Double?) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value.map { String(format: "%.1f°C", $0) } ?? "–").monospacedDigit().foregroundStyle(.secondary)
        }
    }
}

enum AppInfo {
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
    static let email = "neev-c5g"
    static let repository = "neev-c5g/maccool"
    static let home = URL(string: "https://github.com/\(repository)")!
    static let download = home.appending(path: "releases/latest")
}

private struct SettingsPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var updates: UpdateChecker
    @AppStorage("menuBarItems") private var menuBarItems = MenuBarSelection.standard
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Card("일반") {
            row("로그인할 때 맥쿨 열기", detail: loginError) {
                Toggle("로그인할 때 맥쿨 열기", isOn: Binding(get: { opensAtLogin }, set: setOpensAtLogin))
                    .toggleStyle(.switch)
                    .labelsHidden()
            }
            row("새 버전 알림", detail: "하루에 한 번 GitHub에서 확인하고, 새 버전이 있으면 메뉴 막대에 파란 점을 표시합니다.") {
                Toggle("새 버전 알림", isOn: $updates.isEnabled).toggleStyle(.switch).labelsHidden()
            }
        }
        Card("메뉴 막대에 표시") {
            menuBarToggle(.icon)
            // Everything after the icon comes in pairs: temperature and usage, RPM and percent, both gauges.
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 10) {
                ForEach(MenuBarItem.allCases.filter { $0 != .icon }, id: \.self) { menuBarToggle($0) }
            }
            Text("항목이 많으면 메뉴 막대에 자리가 모자라 맥쿨이 보이지 않을 수 있습니다. 모두 끄면 아이콘만 표시합니다.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        Card("팬 도우미") {
            row(helperStatus, detail: "앱을 끄거나 앱이 멈추면 도우미가 팬을 순정 상태로 되돌립니다.") {
                switch model.helper {
                case .notInstalled: Button("설치…") { model.installHelper() }
                case .outdated, .unavailable: Button("다시 설치…") { model.installHelper() }
                case .ready: Button("제거…") { model.uninstallHelper() }
                case .checking: EmptyView()
                }
            }
        }
        Card("정보") {
            row("버전 \(AppInfo.version)", detail: updateStatus) {
                if updates.available != nil {
                    Button("받기…") { NSWorkspace.shared.open(AppInfo.download) }
                } else {
                    Button("새 버전 확인") { Task { await updates.check() } }.disabled(updates.isChecking)
                }
            }
            row("개발자") { Link(AppInfo.email, destination: URL(string: "mailto:\(AppInfo.email)")!) }
            row("GitHub") { Link(AppInfo.repository, destination: AppInfo.home) }
        }
        if model.errorMessage != nil { Notices() }
    }

    @ViewBuilder private func menuBarToggle(_ item: MenuBarItem) -> some View {
        if let title = item.title(fans: model.snapshot?.fans ?? []) {
            Toggle(title, isOn: $menuBarItems[item]).toggleStyle(.checkbox)
        }
    }

    private var updateStatus: String? {
        if updates.isChecking { return "확인하는 중" }
        if let version = updates.available { return "\(version) 버전이 나왔습니다" }
        if updates.lastCheckFailed { return "확인하지 못했습니다. 인터넷 연결을 확인해 주세요." }
        return updates.latest == nil ? nil : "최신 버전입니다"
    }

    private var helperStatus: String {
        switch model.helper {
        case .checking: return "확인하는 중"
        case .notInstalled: return "설치되지 않음"
        case .outdated: return "업데이트 필요"
        case .unavailable: return "응답 없음"
        case .ready: return "설치됨"
        }
    }

    private func setOpensAtLogin(_ on: Bool) {
        loginError = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            loginError = "바꾸지 못했습니다: \(error.localizedDescription)"
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func row<Control: View>(_ title: String, detail: String? = nil, @ViewBuilder control: () -> Control) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail { Text(detail).font(.callout).foregroundStyle(.secondary) }
            }
            Spacer()
            control()
        }
    }
}
