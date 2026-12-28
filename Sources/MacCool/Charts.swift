import Charts
import MacCoolCore
import SwiftUI

/// Temperature and fan speed over the last five minutes. Two charts, because they are two measures.
struct HistoryCharts: View {
    var points: [HistoryPoint]
    var fanNames: [String]
    @State private var selectedDate: Date?

    var body: some View {
        let now = points.last?.date ?? Date()
        let domain = now.addingTimeInterval(-AppModel.historyLength)...now
        let shown = selectedDate.flatMap { date in
            points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        }
        let current = shown ?? points.last

        HStack(spacing: 16) {
            key("CPU", Format.degrees(current?.cpu), .cpu)
            key("GPU", Format.degrees(current?.gpu), .gpu)
            Spacer()
            Text(shown.map { ago($0.date, now) } ?? "지금").foregroundStyle(.secondary)
        }
        .font(.callout)
        chart(domain: domain, shown: shown) {
            ForEach(sampled) { point in
                if let cpu = point.cpu {
                    LineMark(x: .value("시각", point.date), y: .value("온도", cpu), series: .value("종류", "CPU")).foregroundStyle(Color.cpu)
                }
                if let gpu = point.gpu {
                    LineMark(x: .value("시각", point.date), y: .value("온도", gpu), series: .value("종류", "GPU")).foregroundStyle(Color.gpu)
                }
            }
        }
        .chartYScale(domain: 20...100)
        .chartYAxis { axis(values: [20, 60, 100], suffix: "°") }
        .frame(height: 130)
        .accessibilityLabel("최근 5분 동안의 CPU와 GPU 온도")

        HStack(spacing: 16) {
            ForEach(fanNames.indices, id: \.self) { fan in
                key(fanNames[fan], current.flatMap { $0.fans.indices.contains(fan) ? "\(Int($0.fans[fan].rounded()))%" : nil } ?? "–", .fan(fan))
            }
        }
        .font(.callout)
        chart(domain: domain, shown: shown) {
            ForEach(fanNames.indices, id: \.self) { fan in
                ForEach(sampled.filter { $0.fans.indices.contains(fan) }) { point in
                    LineMark(x: .value("시각", point.date), y: .value("속도", point.fans[fan]), series: .value("팬", fanNames[fan]))
                        .foregroundStyle(Color.fan(fan))
                }
            }
        }
        .chartYScale(domain: 0...100)
        .chartYAxis { axis(values: [0, 50, 100], suffix: "%") }
        .frame(height: 90)
        .accessibilityLabel("최근 5분 동안의 팬 속도")
    }

    /// Every other second is plenty at this width.
    private var sampled: [HistoryPoint] {
        points.filter { Int($0.date.timeIntervalSinceReferenceDate) % 2 == 0 }
    }

    private func chart<Lines: ChartContent>(
        domain: ClosedRange<Date>, shown: HistoryPoint?, @ChartContentBuilder lines: () -> Lines
    ) -> some View {
        Chart {
            if let shown {
                RuleMark(x: .value("시각", shown.date)).foregroundStyle(Color.secondary).lineStyle(StrokeStyle(lineWidth: 1))
            }
            lines().lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .chartXScale(domain: domain)
        .chartXAxis {
            AxisMarks(values: stride(from: 0.0, through: AppModel.historyLength, by: 60).map { domain.upperBound.addingTimeInterval(-$0) }) { value in
                AxisValueLabel(anchor: value.index == 0 ? .topTrailing : .top) {
                    if let date = value.as(Date.self) { Text(ago(date, domain.upperBound)) }
                }
            }
        }
        .chartXSelection(value: $selectedDate)
        .chartLegend(.hidden)
    }

    private func axis(values: [Int], suffix: String) -> some AxisContent {
        AxisMarks(position: .leading, values: values) { value in
            AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Color.primary.opacity(0.12))
            AxisValueLabel { if let number = value.as(Int.self) { Text("\(number)\(suffix)") } }
        }
    }

    private func ago(_ date: Date, _ now: Date) -> String {
        let seconds = Int(now.timeIntervalSince(date).rounded())
        if seconds < 1 { return "지금" }
        return seconds % 60 == 0 ? "\(seconds / 60)분 전" : seconds < 60 ? "\(seconds)초 전" : "\(seconds / 60)분 \(seconds % 60)초 전"
    }

    private func key(_ name: String, _ value: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Capsule().fill(color).frame(width: 12, height: 3)
            Text(name).foregroundStyle(.secondary)
            Text(value).fontWeight(.semibold).monospacedDigit()
        }
    }
}

/// Fan speed for each temperature under the current settings, and where the Mac is now.
struct CurveChart: View {
    var settings: CurveSettings
    var snapshot: Snapshot?

    var body: some View {
        let fan = snapshot?.fans.first
        let slowest = fan.map { $0.minimum / $0.maximum * 100 } ?? 25
        let cpu = snapshot?.averageCPU
        let gpu = snapshot?.hottestGPU
        let gpuIsWarmer = (gpu ?? 0) > (cpu ?? 0)

        Chart {
            RectangleMark(xStart: .value("온도", 30), xEnd: .value("온도", settings.startTemperature), yStart: .value("팬", 0), yEnd: .value("팬", 100))
                .foregroundStyle(Color.primary.opacity(0.06))
                .annotation(position: .overlay) { Text("macOS에 맡김").font(.caption).foregroundStyle(.secondary) }
            // Labels point away from each other so they never overlap.
            if let cpu { now("CPU", cpu, labelOnRight: !gpuIsWarmer) }
            if let gpu { now("GPU", gpu, labelOnRight: gpuIsWarmer) }
            ForEach([(settings.startTemperature, slowest), (settings.fullTemperature, 100), (100, 100)], id: \.0) { point in
                LineMark(x: .value("온도", point.0), y: .value("팬", point.1))
            }
            .foregroundStyle(Color.accentColor)
            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .chartXScale(domain: 30...100)
        .chartYScale(domain: 0...100)
        .chartXAxis {
            AxisMarks(values: [30, 40, 50, 60, 70, 80, 90, 100]) { value in
                AxisValueLabel { if let number = value.as(Int.self) { Text("\(number)°") } }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, 50, 100]) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Color.primary.opacity(0.12))
                AxisValueLabel { if let number = value.as(Int.self) { Text("\(number)%") } }
            }
        }
        .frame(height: 170)
        .padding(.top, 14)
        .accessibilityLabel("\(Format.degrees(settings.startTemperature))에서 돌기 시작해 \(Format.degrees(settings.fullTemperature))에서 최대 속도")
    }

    private func now(_ name: String, _ temperature: Double, labelOnRight: Bool) -> some ChartContent {
        RuleMark(x: .value("온도", min(max(temperature, 30), 100)))
            .foregroundStyle(Color.secondary)
            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            .annotation(
                position: .top, alignment: labelOnRight ? .leading : .trailing,
                overflowResolution: .init(x: .fit(to: .chart), y: .disabled)
            ) {
                Text("\(name) \(Format.degrees(temperature))").font(.caption).foregroundStyle(.secondary)
            }
    }
}
