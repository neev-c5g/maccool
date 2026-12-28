import Testing
@testable import MacCoolCore

private let balanced = FanProfile.balanced.settings!

/// Runs the controller once per simulated second.
private func run(
    _ controller: inout FanController, seconds: Int, cpu: Double?, gpu: Double? = 40,
    peak: Double? = nil, cpuUsage: Double = 0.05, gpuUsage: Double = 0, settings: CurveSettings = balanced
) -> FanController.Output {
    var output = FanController.Output(level: 0, engaged: false, reason: .idle)
    for _ in 0..<seconds {
        output = controller.step(
            .init(cpuTemperature: cpu, gpuTemperature: gpu, peakTemperature: peak, cpuUsage: cpuUsage, gpuUsage: gpuUsage, elapsed: 1), settings: settings)
    }
    return output
}

@Suite struct FanControllerTests {
    @Test func staysOutOfTheWayWhenCool() {
        var controller = FanController()
        #expect(run(&controller, seconds: 60, cpu: 45) == .init(level: 0, engaged: false, reason: .idle))
    }

    @Test func speedFollowsTemperature() {
        var controller = FanController()
        let warm = run(&controller, seconds: 40, cpu: 70)
        #expect(warm.engaged && warm.reason == .cpuTemperature)
        #expect(abs(warm.level - 0.5) < 0.02)
        #expect(run(&controller, seconds: 40, cpu: 86).level == 1)
    }

    @Test func gpuHeatAloneSpinsFans() {
        var controller = FanController()
        let output = run(&controller, seconds: 40, cpu: 45, gpu: 75)
        #expect(output.reason == .gpuTemperature)
        #expect(output.level > 0.6)
    }

    @Test func sustainedUsageSpinsFansBeforeHeat() {
        var cpu = FanController()
        let cpuOutput = run(&cpu, seconds: 40, cpu: 48, cpuUsage: 1)
        #expect(cpuOutput.reason == .cpuUsage)
        #expect(abs(cpuOutput.level - 0.5) < 0.02)

        var gpu = FanController()
        #expect(run(&gpu, seconds: 40, cpu: 48, gpuUsage: 1).reason == .gpuUsage)

        var ignoring = FanController()
        var settings = balanced
        settings.usageStrength = 0
        #expect(!run(&ignoring, seconds: 40, cpu: 48, cpuUsage: 1, settings: settings).engaged)
    }

    @Test func ignoresShortUsageBurst() {
        var controller = FanController()
        _ = run(&controller, seconds: 30, cpu: 48)
        #expect(!run(&controller, seconds: 2, cpu: 48, cpuUsage: 1).engaged)
    }

    @Test func overheatingGoesStraightToFull() {
        var controller = FanController()
        _ = run(&controller, seconds: 10, cpu: 50)
        #expect(run(&controller, seconds: 1, cpu: 96) == .init(level: 1, engaged: true, reason: .overheating))
        #expect(run(&controller, seconds: 1, cpu: 90).level == 1, "holds until clearly cooler")
    }

    @Test func oneOverheatingCoreIsEnoughEvenIfTheAverageIsFine() {
        var controller = FanController()
        #expect(run(&controller, seconds: 1, cpu: 60, peak: 96).reason == .overheating)
        var warm = FanController()
        #expect(abs(run(&warm, seconds: 40, cpu: 70, peak: 90).level - 0.5) < 0.02, "below the limit only the average counts")
    }

    @Test func eachFanFollowsItsOwnChipPart() {
        #expect(FanController.source(fan: 0, of: 2) == .cpu && FanController.source(fan: 1, of: 2) == .gpu)
        #expect(FanController.source(fan: 0, of: 1) == .both, "a single fan cools everything")

        var left = FanController(source: .cpu)
        var right = FanController(source: .gpu)
        #expect(abs(run(&left, seconds: 40, cpu: 70, gpu: 45, cpuUsage: 1).level - 0.5) < 0.02)
        #expect(!run(&right, seconds: 40, cpu: 70, gpu: 45, cpuUsage: 1).engaged)

        left = FanController(source: .cpu)
        right = FanController(source: .gpu)
        #expect(!run(&left, seconds: 40, cpu: 45, gpu: 79, gpuUsage: 1).engaged)
        #expect(abs(run(&right, seconds: 40, cpu: 45, gpu: 79, gpuUsage: 1).level - 0.8) < 0.02)
    }

    @Test func overheatingAnywhereRunsBothFans() {
        for source in [FanController.Source.cpu, .gpu] {
            var controller = FanController(source: source)
            #expect(run(&controller, seconds: 1, cpu: 60, gpu: 50, peak: 96).level == 1)
        }
    }

    @Test func fanWithoutItsOwnSensorFollowsTheOther() {
        var right = FanController(source: .gpu)
        #expect(abs(run(&right, seconds: 40, cpu: 70, gpu: nil).level - 0.5) < 0.02)
    }

    @Test func missingSensorsReturnControlToSystem() {
        var controller = FanController()
        _ = run(&controller, seconds: 40, cpu: 80)
        #expect(run(&controller, seconds: 1, cpu: nil, gpu: nil) == .init(level: 0, engaged: false, reason: .noSensor))
    }

    @Test func slowsDownGraduallyThenLetsGo() {
        var controller = FanController()
        let hot = run(&controller, seconds: 60, cpu: 85).level
        let soon = run(&controller, seconds: 10, cpu: 48)
        #expect(soon.level > hot - 0.3 && soon.engaged)
        #expect(run(&controller, seconds: 120, cpu: 48) == .init(level: 0, engaged: false, reason: .idle))
    }

    @Test func doesNotFlipAroundStartTemperature() {
        var controller = FanController()
        var changes = 0
        var last = false
        for second in 0..<600 {
            let cpu = second / 20 % 2 == 0 ? 57.0 : 53.0
            let engaged = run(&controller, seconds: 1, cpu: cpu).engaged
            if engaged != last { changes += 1 }
            last = engaged
        }
        #expect(changes == 1)
    }

    @Test func settingsAreForcedIntoRange() {
        let settings = CurveSettings(startTemperature: 200, fullTemperature: 10, usageStrength: 7).normalized
        #expect(settings == CurveSettings(startTemperature: 80, fullTemperature: 90, usageStrength: 1))
    }
}
