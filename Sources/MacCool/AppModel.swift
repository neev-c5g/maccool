import AppKit
import MacCoolCore
import SwiftUI

enum ControlMode: String { case smart, manual }

enum HelperStatus: Equatable {
    case checking, notInstalled, outdated, ready
    case unavailable
}

struct HistoryPoint: Identifiable {
    var date: Date
    var cpu: Double?
    var gpu: Double?
    /// Each fan's share of top speed, in percent.
    var fans: [Double]
    var id: Date { date }
}

@MainActor
final class AppModel: ObservableObject {
    static let historyLength: TimeInterval = 300

    @Published private(set) var snapshot: Snapshot?
    @Published private(set) var history: [HistoryPoint] = []
    /// What automatic control wants from each fan; empty until the first decision.
    @Published private(set) var outputs: [FanController.Output] = []
    @Published private(set) var helper = HelperStatus.checking
    @Published private(set) var isOn: Bool
    /// Another app keeps changing the fans while ours is on.
    @Published private(set) var isContested = false
    @Published var errorMessage: String?

    @Published var mode: ControlMode { didSet { defaults.set(mode.rawValue, forKey: "mode"); refreshControl() } }
    @Published var profile: FanProfile { didSet { defaults.set(profile.rawValue, forKey: "profile") } }
    @Published private(set) var customSettings: CurveSettings
    /// Per fan, 0 (minimum speed) to 1 (maximum).
    @Published private(set) var manualLevels: [Double]

    let chipName: String
    let sensorsAvailable: Bool

    private let defaults: UserDefaults
    private let client = HelperClient()
    private let samplingQueue = DispatchQueue(label: "com.maccool.sampling", qos: .utility)
    private var timer: DispatchSourceTimer?
    /// One per fan; rebuilt whenever empty.
    private var controllers: [FanController] = []
    private var lastStep: Date?
    private var sleep = SleepState()
    private var requestStarted: Date?
    private var lastHelperCheck = Date.distantPast
    private var contestedSamples: [Date] = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isOn = defaults.bool(forKey: "isOn")
        mode = defaults.string(forKey: "mode").flatMap(ControlMode.init) ?? .smart
        profile = defaults.string(forKey: "profile").flatMap(FanProfile.init) ?? .balanced
        customSettings = (defaults.data(forKey: "customSettings")
            .flatMap { try? JSONDecoder().decode(CurveSettings.self, from: $0) } ?? FanProfile.balanced.settings!).normalized
        manualLevels = defaults.array(forKey: "manualLevels") as? [Double] ?? []

        let sampler = try? SystemSampler()
        chipName = sampler?.chipName ?? "Mac"
        sensorsAvailable = sampler != nil
        if let sampler { startSampling(sampler) }
        observeSleep()
        checkHelper()
    }

    var settings: CurveSettings { profile.settings ?? customSettings }

    /// Changing any value switches to the custom profile, starting from the current one.
    func updateSettings(_ change: (inout CurveSettings) -> Void) {
        var new = settings
        change(&new)
        customSettings = new.normalized
        defaults.set(try? JSONEncoder().encode(customSettings), forKey: "customSettings")
        if profile != .custom { profile = .custom }
    }

    func manualLevel(for fan: Int) -> Double { manualLevels.indices.contains(fan) ? manualLevels[fan] : 0.5 }

    func setManualLevel(_ level: Double, for fan: Int) {
        while manualLevels.count <= fan { manualLevels.append(0.5) }
        manualLevels[fan] = min(max(level, 0), 1)
        defaults.set(manualLevels, forKey: "manualLevels")
    }

    /// Fans are held by some app although ours is off.
    var isHeldByOtherApp: Bool { !isOn && snapshot?.fans.contains(where: \.isManual) == true }

    // MARK: On and off

    func setOn(_ on: Bool) {
        if on, helper != .ready {
            installHelper(thenTurnOn: true)
            return
        }
        isOn = on
        defaults.set(on, forKey: "isOn")
        isContested = false
        contestedSamples = []
        controllers = []
        lastStep = nil
        outputs = []
        if on { refreshControl() } else { restoreSystemControl() }
    }

    func restoreSystemControl() {
        guard helper == .ready else {
            if helper == .notInstalled || helper == .outdated { installHelper(thenTurnOn: false, thenRestore: true) }
            return
        }
        client.restore { [weak self] message in
            if let message { self?.errorMessage = message }
        }
    }

    /// Gives the fans back before quitting. The helper would also do it on its own.
    func prepareToQuit(_ done: @escaping @MainActor @Sendable () -> Void) {
        timer?.cancel()
        guard isOn, helper == .ready else { return done() }
        var finished = false
        let finish: @MainActor @Sendable () -> Void = { if !finished { finished = true; done() } }
        client.restore { _ in finish() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: finish)
    }

    // MARK: Helper

    func installHelper(thenTurnOn: Bool = false, thenRestore: Bool = false) {
        switch HelperInstaller.install() {
        case .cancelled: return
        case .failed(let message): errorMessage = "도우미를 설치하지 못했습니다.\n\(message)"
        case .done:
            client.disconnect()
            checkHelper { [weak self] in
                guard let self, helper == .ready else { return }
                if thenTurnOn { setOn(true) }
                if thenRestore { restoreSystemControl() }
            }
        }
    }

    func uninstallHelper() {
        if isOn { setOn(false) }
        switch HelperInstaller.uninstall() {
        case .cancelled: break
        case .failed(let message): errorMessage = "도우미를 제거하지 못했습니다.\n\(message)"
        case .done:
            client.disconnect()
            checkHelper()
        }
    }

    private func checkHelper(_ completion: (() -> Void)? = nil) {
        lastHelperCheck = Date()
        guard FileManager.default.fileExists(atPath: HelperInfo.toolPath) else {
            helper = .notInstalled
            completion?()
            return
        }
        client.version { [weak self] version in
            guard let self else { return }
            switch version {
            case nil: helper = .unavailable
            case HelperInfo.version: helper = .ready
            default: helper = .outdated
            }
            completion?()
        }
    }

    // MARK: Control loop

    private func startSampling(_ sampler: SystemSampler) {
        let timer = DispatchSource.makeTimerSource(queue: samplingQueue)
        timer.schedule(deadline: .now(), repeating: 1, leeway: .milliseconds(100))
        timer.setEventHandler { [weak self] in
            let snapshot = sampler.sample()
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.receive(snapshot) } }
        }
        timer.resume()
        self.timer = timer
    }

    private func receive(_ new: Snapshot) {
        snapshot = new
        history.append(HistoryPoint(
            date: new.date, cpu: new.averageCPU, gpu: new.hottestGPU, fans: new.fans.map { $0.share * 100 }))
        history.removeAll { new.date.timeIntervalSince($0.date) > Self.historyLength }

        if helper != .ready, new.date.timeIntervalSince(lastHelperCheck) > 5 { checkHelper() }
        refreshControl()
    }

    private func refreshControl() {
        guard isOn, !sleep.isAsleep, helper == .ready, let snapshot, !snapshot.fans.isEmpty else { return }

        if controllers.count != snapshot.fans.count {
            controllers = snapshot.fans.indices.map {
                FanController(source: FanController.source(fan: $0, of: snapshot.fans.count))
            }
        }
        // The controllers also run in manual mode, so overheating still forces full speed.
        let elapsed = lastStep.map { snapshot.date.timeIntervalSince($0) } ?? 1
        if elapsed > 0 {
            lastStep = snapshot.date
            let input = FanController.Input(
                cpuTemperature: snapshot.averageCPU, gpuTemperature: snapshot.hottestGPU,
                peakTemperature: [snapshot.hottestCPU, snapshot.hottestGPU].compactMap { $0 }.max(),
                cpuUsage: snapshot.cpuUsage, gpuUsage: snapshot.gpuUsage ?? 0, elapsed: elapsed)
            let new = controllers.indices.map { controllers[$0].step(input, settings: settings) }
            if new != outputs { outputs = new }
        }
        guard outputs.count == snapshot.fans.count else { return }

        switch mode {
        case .smart where !outputs.contains(where: \.engaged):
            if snapshot.fans.contains(where: \.isManual) { restoreSystemControl() }
        case .smart:
            // macOS control is all or nothing: a fan with nothing to do runs at its minimum
            // while the other one is working.
            send(zip(snapshot.fans, outputs).map { $0.rpm(level: $1.level) })
        case .manual:
            send(snapshot.fans.map { $0.rpm(level: isOverheating ? 1 : manualLevel(for: $0.id)) })
        }
    }

    private func send(_ targets: [Double]) {
        if let started = requestStarted {
            // One request at a time. A helper that never answers gets a fresh connection.
            guard Date().timeIntervalSince(started) > 5 else { return }
            client.disconnect()
            helper = .unavailable
            requestStarted = nil
            return
        }
        requestStarted = Date()
        client.setTargets(targets) { [weak self] result in
            guard let self else { return }
            requestStarted = nil
            switch result {
            case .success(let overridden): noteOverride(overridden)
            case .failure(let failure):
                helper = .unavailable
                if isOn { errorMessage = failure.message }
            }
            // The switch may have been turned off while this request was on its way.
            if !isOn { restoreSystemControl() }
        }
    }

    private func noteOverride(_ overridden: Bool) {
        let now = Date()
        if overridden { contestedSamples.append(now) }
        contestedSamples.removeAll { now.timeIntervalSince($0) > 30 }
        let contested = contestedSamples.count >= 3
        if contested != isContested { isContested = contested }
    }

    private func observeSleep() {
        let events: [(Notification.Name, SleepState.Event)] = [
            (NSWorkspace.willSleepNotification, .willSleep),
            (NSWorkspace.didWakeNotification, .didWake),
            (NSWorkspace.screensDidSleepNotification, .screensDidSleep),
            (NSWorkspace.screensDidWakeNotification, .screensDidWake),
        ]
        for (name, event) in events {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.handleSleep(event) }
            }
        }
    }

    private func handleSleep(_ event: SleepState.Event) {
        guard sleep.handle(event) else { return }
        // Going to sleep only stops the requests. Giving the fans back at once would stop them,
        // and a sleep that is called off seconds later then costs 10 to 20 s of spinning up again.
        // If the Mac does sleep, the helper's watchdog gives them back within its first
        // seconds awake, also when it only wakes in the background.
        if !sleep.isAsleep {
            controllers = []
            lastStep = nil
        }
    }
}

// MARK: - Wording

extension AppModel {
    private var isOverheating: Bool { outputs.contains { $0.reason == .overheating } }

    var statusText: String {
        guard sensorsAvailable else { return "이 맥의 센서에 연결할 수 없습니다" }
        guard isOn else {
            return isHeldByOtherApp ? "다른 앱이 팬 속도를 고정하고 있습니다" : "순정 상태 · macOS가 팬을 조절합니다"
        }
        switch helper {
        case .ready: break
        case .checking: return "팬 도우미를 확인하고 있습니다"
        case .notInstalled: return "팬 도우미가 설치되지 않았습니다"
        case .outdated: return "팬 도우미를 업데이트해야 합니다"
        case .unavailable: return "팬 도우미에 다시 연결하고 있습니다"
        }
        if isOverheating { return "과열 · 최대 속도로 식히고 있습니다" }
        if mode == .manual { return "직접 정한 속도로 고정하고 있습니다" }
        guard outputs.contains(where: \.engaged) else {
            return outputs.contains { $0.reason == .noSensor }
                ? "온도를 읽지 못해 macOS에 맡겼습니다" : "충분히 시원해서 macOS에 맡겨 두었습니다"
        }
        let fans = snapshot?.fans ?? []
        if fans.count == 1, let output = outputs.first {
            if output.reason == .coolingDown { return "팬 속도를 천천히 줄이고 있습니다" }
            return "\(phrase(output.reason))에 맞춰 돌리고 있습니다"
        }
        return zip(fans, outputs).map { "\($0.name): \(phrase($1.reason))" }.joined(separator: "\n")
    }

    /// What a fan is reacting to.
    private func phrase(_ reason: FanController.Reason) -> String {
        switch reason {
        case .cpuTemperature: return "CPU 온도 \(Format.degrees(snapshot?.averageCPU))"
        case .gpuTemperature: return "GPU 온도 \(Format.degrees(snapshot?.hottestGPU))"
        case .cpuUsage: return "CPU 사용량 \(Format.percent(snapshot?.cpuUsage))"
        case .gpuUsage: return "GPU 사용량 \(Format.percent(snapshot?.gpuUsage))"
        case .coolingDown: return "속도 줄이는 중"
        case .overheating: return "과열"
        case .idle, .noSensor: return "최저 속도"
        }
    }

    var statusSymbol: String {
        if isOn && isOverheating { return "exclamationmark.triangle.fill" }
        if isHeldByOtherApp { return "lock.fill" }
        return isOn ? "wind" : "apple.logo"
    }
}

extension FanProfile {
    var title: String {
        switch self {
        case .quiet: return "조용하게"
        case .balanced: return "균형"
        case .cool: return "시원하게"
        case .custom: return "직접 설정"
        }
    }
}
