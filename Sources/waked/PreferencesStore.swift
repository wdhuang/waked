import Foundation

final class PreferencesStore {
    private enum Keys {
        static let isEnabled = "waked.isEnabled"
        static let allowDisplaySleep = "waked.allowDisplaySleep"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var isEnabled: Bool {
        get {
            if defaults.object(forKey: Keys.isEnabled) == nil {
                return true
            }
            return defaults.bool(forKey: Keys.isEnabled)
        }
        set {
            defaults.set(newValue, forKey: Keys.isEnabled)
        }
    }

    var allowDisplaySleep: Bool {
        get {
            if defaults.object(forKey: Keys.allowDisplaySleep) == nil {
                return true
            }
            return defaults.bool(forKey: Keys.allowDisplaySleep)
        }
        set {
            defaults.set(newValue, forKey: Keys.allowDisplaySleep)
        }
    }
}
