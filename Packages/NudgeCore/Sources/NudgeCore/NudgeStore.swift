import Foundation
import Darwin

/// Thread-safe, cross-process persistence backed by App Group UserDefaults
/// with an automatic JSON file mirror inside the App Group container.
public final class NudgeStore: @unchecked Sendable {
    public static let shared = NudgeStore()

    private let defaults: UserDefaults
    private let containerURL: URL?
    private let configKey = "nudge.configuration.v1"
    private let stateKey = "nudge.runtime_state.v1"
    private let lock = NSLock()

    public init(suiteName: String = NudgeConstants.appGroupID) {
        self.defaults = UserDefaults(suiteName: suiteName) ?? .standard
        self.containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: suiteName)
    }

    public func loadConfiguration() -> AppConfiguration {
        lock.lock()
        defer { lock.unlock() }

        if let data = readData(key: configKey, fileName: "config.json"),
           let decoded = try? JSONDecoder().decode(AppConfiguration.self, from: data) {
            return decoded
        }
        // The default QR code is random. Keep the first code even before a rule is saved.
        let initial = AppConfiguration()
        if readData(key: configKey, fileName: "config.json") == nil,
           let data = try? JSONEncoder().encode(initial) {
            writeData(data, key: configKey, fileName: "config.json")
        }
        return initial
    }

    public func saveConfiguration(_ config: AppConfiguration) {
        lock.lock()
        defer { lock.unlock() }

        guard let data = try? JSONEncoder().encode(config) else { return }
        writeData(data, key: configKey, fileName: "config.json")
    }

    // Lock the entire read/modify/write across app and extensions. The JSON file
    // itself is replaced atomically, so use a separate stable file for the lock.
    private func withRuntimeLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        guard let url = containerURL?.appendingPathComponent("state.lock") else { return body() }
        let fd = open(url.path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard fd >= 0 else { return body() }
        defer { close(fd) }
        while flock(fd, LOCK_EX) != 0 {
            if errno != EINTR { return body() }
        }
        defer { flock(fd, LOCK_UN) }
        return body()
    }

    public func loadRuntimeState(now: Date = Date()) -> DailyRuntimeState {
        withRuntimeLock { readRuntimeState(now: now) }
    }

    private func readRuntimeState(now: Date) -> DailyRuntimeState {
        var state: DailyRuntimeState
        if let data = readData(key: stateKey, fileName: "state.json"),
           let decoded = try? JSONDecoder().decode(DailyRuntimeState.self, from: data) {
            state = decoded
        } else {
            state = DailyRuntimeState(dayKey: DailyRuntimeState.todayKey(for: now))
        }

        if state.rolloverIfNeeded(now: now) {
            if let data = try? JSONEncoder().encode(state) {
                writeData(data, key: stateKey, fileName: "state.json")
            }
        }
        return state
    }

    @discardableResult
    public func mutateRuntimeState(now: Date = Date(), _ body: (inout DailyRuntimeState) -> Void) -> DailyRuntimeState {
        withRuntimeLock {
            var state = readRuntimeState(now: now)
            let previous = state
            body(&state)
            if state != previous, let data = try? JSONEncoder().encode(state) {
                writeData(data, key: stateKey, fileName: "state.json")
            }
            return state
        }
    }

    private func readData(key: String, fileName: String) -> Data? {
        if let url = containerURL?.appendingPathComponent(fileName),
           let fileData = try? Data(contentsOf: url),
           !fileData.isEmpty {
            return fileData
        }
        return defaults.data(forKey: key)
    }

    private func writeData(_ data: Data, key: String, fileName: String) {
        defaults.set(data, forKey: key)
        if let url = containerURL?.appendingPathComponent(fileName) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
