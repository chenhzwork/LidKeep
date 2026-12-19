import Foundation

final class Preferences {
    static let shared = Preferences()

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let autoEnableOnPlugIn = "autoEnableOnPlugIn"
        static let autoDisableOnUnplug = "autoDisableOnUnplug"
        static let autoSleepDisplayOnLidClose = "autoSleepDisplayOnLidClose"
        static let autoDisableOnLowBattery = "autoDisableOnLowBattery"
        static let lowBatteryThreshold = "lowBatteryThreshold"
        static let restoreOnQuit = "restoreOnQuit"
    }

    private init() {
        defaults.register(defaults: [
            Keys.autoEnableOnPlugIn: true,
            Keys.autoDisableOnUnplug: true,
            Keys.autoSleepDisplayOnLidClose: true,
            Keys.autoDisableOnLowBattery: true,
            Keys.lowBatteryThreshold: 20,
            Keys.restoreOnQuit: true
        ])
    }

    var autoEnableOnPlugIn: Bool {
        get { defaults.bool(forKey: Keys.autoEnableOnPlugIn) }
        set { defaults.set(newValue, forKey: Keys.autoEnableOnPlugIn) }
    }

    var autoSleepDisplayOnLidClose: Bool {
        get { defaults.bool(forKey: Keys.autoSleepDisplayOnLidClose) }
        set { defaults.set(newValue, forKey: Keys.autoSleepDisplayOnLidClose) }
    }

    var autoDisableOnUnplug: Bool {
        get { defaults.bool(forKey: Keys.autoDisableOnUnplug) }
        set { defaults.set(newValue, forKey: Keys.autoDisableOnUnplug) }
    }

    var autoDisableOnLowBattery: Bool {
        get { defaults.bool(forKey: Keys.autoDisableOnLowBattery) }
        set { defaults.set(newValue, forKey: Keys.autoDisableOnLowBattery) }
    }

    var lowBatteryThreshold: Int {
        get {
            let value = defaults.integer(forKey: Keys.lowBatteryThreshold)
            return value > 0 ? value : 20
        }
        set { defaults.set(newValue, forKey: Keys.lowBatteryThreshold) }
    }

    var restoreOnQuit: Bool {
        get { defaults.bool(forKey: Keys.restoreOnQuit) }
        set { defaults.set(newValue, forKey: Keys.restoreOnQuit) }
    }
}
