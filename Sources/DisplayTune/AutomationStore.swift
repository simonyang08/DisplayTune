import DisplayTuneCore
import Foundation

final class AutomationStore {
    private let defaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private let storageKey = "automation-settings"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> AutomationSettings {
        guard
            let data = defaults.data(forKey: storageKey),
            let settings = try? decoder.decode(AutomationSettings.self, from: data)
        else {
            return .default
        }
        return settings
    }

    func save(_ settings: AutomationSettings) {
        guard let data = try? encoder.encode(settings) else { return }
        defaults.set(data, forKey: storageKey)
    }
}
