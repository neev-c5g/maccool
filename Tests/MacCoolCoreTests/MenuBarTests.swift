import Foundation
import Testing
@testable import MacCoolCore

@Suite struct MenuBarTests {
    private func snapshot(fans: Int) -> Snapshot {
        Snapshot(
            date: Date(),
            cores: [
                CoreReading(id: 0, kind: .efficiency, number: 1, usage: 0.2, temperature: 50),
                CoreReading(id: 1, kind: .performance, number: 1, usage: 0.6, temperature: 70),
            ],
            otherCPUTemperatures: [], gpuUsage: 0.07,
            gpuTemperatures: [SensorReading(id: "Tg0f", name: "GPU 1", value: 48, unit: .celsius)],
            fans: [
                FanReading(id: 0, name: "CPU 팬", rpm: 900, minimum: 500, maximum: 1000, isManual: true),
                FanReading(id: 1, name: "GPU 팬", rpm: 500, minimum: 500, maximum: 1000, isManual: true),
            ].prefix(fans).map { $0 },
            temperatures: [], electrical: [])
    }

    @Test func showsOnlyChosenItemsAndTheAverageTemperature() {
        #expect(MenuBarSelection([.icon, .cpuTemperature]).text(snapshot(fans: 2)) == "CPU 60°")
        #expect(MenuBarSelection([.gpuUsage, .firstFanRPM]).text(snapshot(fans: 2)) == "GPU 7%  CPU팬 900rpm")
    }

    /// Values read from an M2 Pro whose performance cores were asleep.
    @Test func sleepingCoresDoNotCountTowardsTheAverage() {
        let raw = [47.0, 44.6, 46.7, 45.0, 6.7, 4.6, 6.7, 4.6, 6.7, 4.6, 6.7, 4.6]
        var snapshot = snapshot(fans: 2)
        snapshot.cores = raw.enumerated().map {
            CoreReading(id: $0, kind: .efficiency, number: $0 + 1, usage: 0, temperature: SystemSampler.plausibleDieTemperature($1))
        }
        #expect(abs(snapshot.averageCPU! - 45.8) < 0.1)
    }

    @Test func showsEverything() {
        let all = MenuBarSelection(Set(MenuBarItem.allCases))
        #expect(all.text(snapshot(fans: 2)) == "CPU 60° 40% 팬 90%  GPU 48° 7% 팬 50%  CPU팬 900rpm 90%  GPU팬 500rpm 50%")
        #expect(all.text(snapshot(fans: 1)) == "CPU 60° 40% 팬 90%  GPU 48° 7%  팬 900rpm 90%")
    }

    @Test func eachFanGaugeFollowsTheChipItCools() {
        let selection = MenuBarSelection([.cpuTemperature, .gpuTemperature, .firstFanGauge, .secondFanGauge])
        #expect(selection.segments(snapshot(fans: 2)) == [
            MenuBarSegment(text: "CPU 60°", gauge: 0.9), MenuBarSegment(text: "GPU 48°", gauge: 0.5),
        ])
        #expect(selection.segments(snapshot(fans: 0)).map(\.gauge) == [nil, nil])
        #expect(MenuBarSelection([.secondFanGauge]).segments(snapshot(fans: 2)) == [MenuBarSegment(text: "GPU", gauge: 0.5)])
    }

    @Test func metersTurnRedOnlyWhenNearlyFull() {
        #expect([0, 0.5, 0.69].map(LoadLevel.init) == [.normal, .normal, .normal])
        #expect([0.7, 0.89].map(LoadLevel.init) == [.high, .high])
        #expect([0.9, 1, 1.2].map(LoadLevel.init) == [.full, .full, .full])
        #expect(LoadLevel(0.896) == .full, "shown as 90%")
    }

    @Test func iconStaysWhenNothingElseIsVisible() {
        #expect(MenuBarSelection([]).showsIcon(snapshot(fans: 2)))
        #expect(MenuBarSelection([.secondFanRPM, .secondFanGauge]).showsIcon(snapshot(fans: 1)), "chosen fan doesn't exist")
        #expect(!MenuBarSelection([.cpuUsage]).showsIcon(snapshot(fans: 2)))
    }

    @Test func survivesSavingAndUnknownValues() {
        for item in MenuBarItem.allCases {
            #expect(MenuBarSelection(rawValue: MenuBarSelection([item]).rawValue) == MenuBarSelection([item]))
        }
        #expect(MenuBarSelection(rawValue: "")?.items == [])
        #expect(MenuBarSelection(rawValue: "cpuUsage,removedItem")?.items == [.cpuUsage])
    }

    @Test func offersOnlyFansTheMacHas() {
        let titles = MenuBarItem.allCases.compactMap { $0.title(fans: snapshot(fans: 1).fans) }
        #expect(titles.count == 8)
        #expect(MenuBarItem.secondFanShare.title(fans: snapshot(fans: 2).fans) == "GPU 팬 속도 (%)")
    }
}
