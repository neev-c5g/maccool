import Foundation
import MacCoolCore

/// Talks to the root helper. Completions arrive on the main queue, exactly once each.
@MainActor
final class HelperClient {
    private var connection: NSXPCConnection?

    func version(_ completion: @escaping @MainActor (Int?) -> Void) {
        let once = Once(completion)
        proxy { _ in once(nil) }?.version { once($0) }
    }

    /// Succeeds with true when another app had changed the fans since the last call.
    func setTargets(_ rpm: [Double], _ completion: @escaping @MainActor (Result<Bool, HelperFailure>) -> Void) {
        let once = Once(completion)
        proxy { once(.failure(HelperFailure(message: $0))) }?.setFanTargets(rpm) { message, overridden in
            once(message.map { .failure(HelperFailure(message: $0)) } ?? .success(overridden))
        }
    }

    /// Completes with an error message, or nil on success.
    func restore(_ completion: @escaping @MainActor (String?) -> Void) {
        let once = Once(completion)
        proxy { once($0) }?.restoreAutomatic { once($0) }
    }

    func disconnect() {
        connection?.invalidate()
        connection = nil
    }

    private func proxy(onError: @escaping @Sendable (String) -> Void) -> HelperProtocol? {
        if connection == nil {
            let new = NSXPCConnection(machServiceName: HelperInfo.label, options: .privileged)
            new.remoteObjectInterface = NSXPCInterface(with: HelperProtocol.self)
            new.invalidationHandler = { [weak self, weak new] in
                Task { @MainActor in if let self, self.connection === new { self.connection = nil } }
            }
            new.resume()
            connection = new
        }
        return connection?.remoteObjectProxyWithErrorHandler { _ in onError("팬 도우미가 응답하지 않습니다.") } as? HelperProtocol
    }
}

struct HelperFailure: Error { var message: String }

private final class Once<Value>: @unchecked Sendable {
    private var completion: (@MainActor (Value) -> Void)?
    private let lock = NSLock()

    init(_ completion: @escaping @MainActor (Value) -> Void) { self.completion = completion }

    func callAsFunction(_ value: Value) {
        lock.lock()
        let completion = self.completion
        self.completion = nil
        lock.unlock()
        guard let completion else { return }
        DispatchQueue.main.async { MainActor.assumeIsolated { completion(value) } }
    }
}
