import Foundation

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
        return AppConfiguration()
    }

    public func saveConfiguration(_ config: AppConfiguration) {
        lock.lock()
        defer { lock.unlock() }

        guard let data = try? JSONEncoder().encode(config) else { return }
        writeData(data, key: configKey, fileName: "config.json")
    }

    public func loadRuntimeState(now: Date = Date()) -> DailyRuntimeState {
        lock.lock()
        defer { lock.unlock() }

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

    public func saveRuntimeState(_ state: DailyRuntimeState) {
        lock.lock()
        defer { lock.unlock() }

        guard let data = try? JSONEncoder().encode(state) else { return }
        writeData(data, key: stateKey, fileName: "state.json")
    }

    @discardableResult
    public func mutateRuntimeState(now: Date = Date(), _ body: (inout DailyRuntimeState) -> Void) -> DailyRuntimeState {
        var state = loadRuntimeState(now: now)
        body(&state)
        saveRuntimeState(state)
        return state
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
