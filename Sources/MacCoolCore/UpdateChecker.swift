import Combine
import Foundation

/// A version number such as "1.10". Release tags write it as "v1.10".
public struct AppVersion: Comparable, CustomStringConvertible, Sendable {
    public let description: String
    private let parts: [Int]

    public init?(_ text: String) {
        description = text.hasPrefix("v") ? String(text.dropFirst()) : text
        var parts: [Int] = []
        for part in description.split(separator: ".", omittingEmptySubsequences: false) {
            guard let number = Int(part), number >= 0 else { return nil }
            parts.append(number)
        }
        while parts.count > 1, parts.last == 0 { parts.removeLast() }
        self.parts = parts
    }

    public static func == (a: AppVersion, b: AppVersion) -> Bool { a.parts == b.parts }
    public static func < (a: AppVersion, b: AppVersion) -> Bool { a.parts.lexicographicallyPrecedes(b.parts) }
}

/// Asks GitHub once a day whether a newer version has been released.
@MainActor
public final class UpdateChecker: ObservableObject {
    public typealias Fetch = @Sendable () async throws -> Data

    static let interval: TimeInterval = 24 * 60 * 60

    /// The version that is running.
    public let current: AppVersion?
    /// The newest release, once known.
    @Published public private(set) var latest: AppVersion?
    @Published public private(set) var isChecking = false
    @Published public private(set) var lastCheckFailed = false
    @Published public var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: "checksForUpdates")
            if isEnabled { Task { await checkIfDue() } }
        }
    }
    @Published private var skipped: AppVersion?

    private let defaults: UserDefaults
    private let fetch: Fetch
    private var lastSuccess: Date?
    private var timer: Timer?

    public init(current: String?, defaults: UserDefaults = .standard, fetch: @escaping Fetch) {
        self.current = current.flatMap(AppVersion.init)
        self.defaults = defaults
        self.fetch = fetch
        isEnabled = defaults.object(forKey: "checksForUpdates") as? Bool ?? true
        skipped = defaults.string(forKey: "skippedVersion").flatMap(AppVersion.init)
    }

    /// The newest release, if it is newer than the running version.
    public var available: AppVersion? {
        guard let latest, let current, latest > current else { return nil }
        return latest
    }

    /// The new version to point out to the user: not when they turned that off or dismissed this version.
    public var announced: AppVersion? { isEnabled && available != skipped ? available : nil }

    /// Stops pointing out this version. The next one is announced again.
    public func skipAvailable() {
        guard let available else { return }
        skipped = available
        defaults.set(available.description, forKey: "skippedVersion")
    }

    /// Checks now and then once a day.
    public func start() {
        Task { await checkIfDue() }
        // Hourly, so that a check missed while offline or asleep is soon made up for.
        let timer = Timer.scheduledTimer(withTimeInterval: 60 * 60, repeats: true) { [weak self] _ in
            Task { await self?.checkIfDue() }
        }
        timer.tolerance = 5 * 60
        self.timer = timer
    }

    func checkIfDue(now: Date = Date()) async {
        guard isEnabled else { return }
        if let lastSuccess, abs(now.timeIntervalSince(lastSuccess)) < Self.interval { return }
        await check(now: now)
    }

    public func check(now: Date = Date()) async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        do {
            latest = try Self.version(inRelease: try await fetch())
            lastSuccess = now
            lastCheckFailed = false
        } catch {
            lastCheckFailed = true
        }
    }

    static func version(inRelease data: Data) throws -> AppVersion {
        struct Release: Decodable { var tag_name: String }
        guard let version = AppVersion(try JSONDecoder().decode(Release.self, from: data).tag_name) else {
            throw URLError(.cannotParseResponse)
        }
        return version
    }

    /// GitHub's public description of the newest release. Drafts and prereleases don't count.
    public nonisolated static func latestRelease(of repository: String) -> Fetch {
        {
            var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.timeoutInterval = 20
            let session = URLSession(configuration: .ephemeral)
            defer { session.finishTasksAndInvalidate() }
            let (data, response) = try await session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            return data
        }
    }
}
