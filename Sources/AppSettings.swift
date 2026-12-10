import Foundation
import Combine

/// 用户偏好。全部落在 UserDefaults，键名集中在这里，避免散落。
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private enum Key {
        static let maxHours = "maxHours"
        static let minBattery = "minBattery"
        static let requireAC = "requireAC"
        static let autoStart = "autoStart"
        static let autoLid = "autoLid"
        static let graceMinutes = "graceMinutes"
        static let lidModeDefault = "lidModeDefault"
    }

    @Published var maxHours: Double { didSet { save(maxHours, Key.maxHours) } }
    @Published var minBattery: Double { didSet { save(minBattery, Key.minBattery) } }
    @Published var requireAC: Bool { didSet { save(requireAC, Key.requireAC) } }
    @Published var autoStart: Bool { didSet { save(autoStart, Key.autoStart) } }
    @Published var autoLid: Bool { didSet { save(autoLid, Key.autoLid) } }
    @Published var graceMinutes: Double { didSet { save(graceMinutes, Key.graceMinutes) } }
    @Published var lidModeDefault: Bool { didSet { save(lidModeDefault, Key.lidModeDefault) } }

    private let defaults = UserDefaults.standard

    private init() {
        defaults.register(defaults: [
            Key.maxHours: 4.0,
            Key.minBattery: 20.0,
            Key.requireAC: true,
            Key.autoStart: false,
            Key.autoLid: false,
            Key.graceMinutes: 10.0,
            Key.lidModeDefault: false
        ])
        maxHours = defaults.double(forKey: Key.maxHours)
        minBattery = defaults.double(forKey: Key.minBattery)
        requireAC = defaults.bool(forKey: Key.requireAC)
        autoStart = defaults.bool(forKey: Key.autoStart)
        autoLid = defaults.bool(forKey: Key.autoLid)
        graceMinutes = defaults.double(forKey: Key.graceMinutes)
        lidModeDefault = defaults.bool(forKey: Key.lidModeDefault)
    }

    private func save(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
    }
}
