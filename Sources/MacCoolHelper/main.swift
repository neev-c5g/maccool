import Foundation
import MacCoolCore

// Root helper: writes fan speeds for the app and hands control back to macOS when the app
// turns the feature off, quits, crashes or stops responding.

let queue = DispatchQueue(label: "com.maccool.helper.fans")

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

guard let flag = CommandLine.arguments.firstIndex(of: "--uid"),
      CommandLine.arguments.indices.contains(flag + 1),
      let allowedUser = uid_t(CommandLine.arguments[flag + 1]) else { fail("usage: --uid <uid>") }
guard let smc = try? SMC() else { fail("cannot open AppleSMC") }

let driver = FanDriver(smc: smc)

// The marker survives a crash, so a restarted helper knows it left the fans in manual mode.
let marker = "/var/run/\(HelperInfo.label).active"
driver.onActiveChange = { active in
    if active {
        FileManager.default.createFile(atPath: marker, contents: nil)
    } else {
        try? FileManager.default.removeItem(atPath: marker)
    }
}
if FileManager.default.fileExists(atPath: marker), (try? driver.restore()) != nil {
    try? FileManager.default.removeItem(atPath: marker)
}

final class Service: NSObject, HelperProtocol {
    private let driver: FanDriver
    private let queue: DispatchQueue

    init(driver: FanDriver, queue: DispatchQueue) {
        self.driver = driver
        self.queue = queue
    }

    func version(reply: @escaping (Int) -> Void) { reply(HelperInfo.version) }

    func setFanTargets(_ rpm: [Double], reply: @escaping (String?, Bool) -> Void) {
        queue.async { [driver] in
            do { reply(nil, try driver.apply(targets: rpm)) } catch { reply(error.localizedDescription, false) }
        }
    }

    func restoreAutomatic(reply: @escaping (String?) -> Void) {
        queue.async { [driver] in
            do { try driver.restore(); reply(nil) } catch { reply(error.localizedDescription) }
        }
    }
}

final class ListenerDelegate: NSObject, NSXPCListenerDelegate {
    private let driver: FanDriver
    private let queue: DispatchQueue
    private let allowedUser: uid_t

    init(driver: FanDriver, queue: DispatchQueue, allowedUser: uid_t) {
        self.driver = driver
        self.queue = queue
        self.allowedUser = allowedUser
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        guard connection.effectiveUserIdentifier == allowedUser else { return false }
        connection.exportedInterface = NSXPCInterface(with: HelperProtocol.self)
        connection.exportedObject = Service(driver: driver, queue: queue)
        connection.invalidationHandler = { [driver, queue] in
            queue.async { if driver.isActive { try? driver.restore() } }
        }
        connection.resume()
        return true
    }
}

let watchdog = DispatchSource.makeTimerSource(queue: queue)
watchdog.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(200))
watchdog.setEventHandler { driver.checkWatchdog() }
watchdog.resume()

let signals = [SIGTERM, SIGINT].map { number -> DispatchSourceSignal in
    signal(number, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: number, queue: queue)
    source.setEventHandler {
        if driver.isActive { try? driver.restore() }
        exit(0)
    }
    source.resume()
    return source
}

let delegate = ListenerDelegate(driver: driver, queue: queue, allowedUser: allowedUser)
let listener = NSXPCListener(machServiceName: HelperInfo.label)
listener.delegate = delegate
listener.resume()
withExtendedLifetime((watchdog, signals, delegate, listener)) { dispatchMain() }
