import DisplayTuneCore
import Foundation

final class ProfileStore {
    private let defaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load(for key: String) -> DisplayProfile? {
        guard
            let data = defaults.data(forKey: storageKey(key)),
            let profile = try? decoder.decode(DisplayProfile.self, from: data)
        else {
            return nil
        }
        return profile
    }

    func save(_ profile: DisplayProfile, for key: String) {
        guard let data = try? encoder.encode(profile) else { return }
        defaults.set(data, forKey: storageKey(key))
    }

    private func storageKey(_ key: String) -> String {
        "display-profile.\(key)"
    }
}
