import MacCoolCore
import SwiftUI

/// The menu bar panel: everything used day to day, without opening the app.
struct WidgetView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("widgetShowsMore") private var showsMore = false
    var openApp: () -> Void

    var body: some View {
        // Scrolls only when the screen is too short for everything.
        ScrollView { content }
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: 340)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            MasterSwitch()
            Notices()

            if let snapshot = model.snapshot {
                Divider()
                VStack(spacing: 8) {
                    FanRows(fans: snapshot.fans)
                    if model.isOn { FanModeControls().padding(.top, 2) }
                }
                Divider()
                VStack(spacing: 8) {
                    ChipRow(name: "CPU", usage: snapshot.cpuUsage, temperature: snapshot.averageCPU)
                    ChipRow(name: "GPU", usage: snapshot.gpuUsage, temperature: snapshot.hottestGPU)
                }
                CoreGrid(cores: snapshot.cores)
                Divider()
                Button { showsMore.toggle() } label: {
                    HStack {
                        Text("센서 더 보기")
                        Spacer()
                        Image(systemName: "chevron.right").rotationEffect(.degrees(showsMore ? 90 : 0)).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(showsMore ? "펼침" : "접힘")
                if showsMore {
                    VStack(spacing: 5) {
                        SensorRows(sensors: snapshot.gpuTemperatures + snapshot.temperatures + snapshot.electrical)
                    }
                    .font(.callout)
                }
            }

            Divider()
            HStack {
                Button("맥쿨 열기", action: openApp)
                Spacer()
                Button("종료") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
        }
        .padding(14)
    }
}
