import Foundation

@MainActor final class PreferencesModel: ObservableObject {
    private let defaults = UserDefaults.standard

    @Published var systemMonitoringEnabled: Bool { didSet { defaults.set(systemMonitoringEnabled, forKey: Keys.systemMonitoring) } }
    @Published var windowManagerEnabled: Bool { didSet { defaults.set(windowManagerEnabled, forKey: Keys.windowManager) } }
    @Published var clipboardHistoryEnabled: Bool { didSet { defaults.set(clipboardHistoryEnabled, forKey: Keys.clipboardHistory) } }
    @Published var keyboardCleaningEnabled: Bool { didSet { defaults.set(keyboardCleaningEnabled, forKey: Keys.keyboardCleaning) } }
    @Published var preventSleepEnabled: Bool { didSet { defaults.set(preventSleepEnabled, forKey: Keys.preventSleep) } }
    @Published var brightness: Double { didSet { defaults.set(brightness, forKey: Keys.brightness) } }
    @Published var launchOnStart: Bool { didSet { defaults.set(launchOnStart, forKey: Keys.launchOnStart) } }
    @Published var automaticUpdates: Bool { didSet { defaults.set(automaticUpdates, forKey: Keys.automaticUpdates) } }
    @Published var updateFrequency: String { didSet { defaults.set(updateFrequency, forKey: Keys.updateFrequency) } }
    @Published var internetPlanMbps: Double { didSet { defaults.set(internetPlanMbps, forKey: Keys.internetPlanMbps) } }
    @Published var internetAutoDetect: Bool { didSet { defaults.set(internetAutoDetect, forKey: Keys.internetAutoDetect) } }
    @Published var animationSpeed: String { didSet { defaults.set(animationSpeed, forKey: Keys.animationSpeed) } }
    @Published var listWidth: String { didSet { defaults.set(listWidth, forKey: Keys.listWidth) } }
    @Published var itemPreviewSize: String { didSet { defaults.set(itemPreviewSize, forKey: Keys.itemPreviewSize) } }
    @Published var clipboardItemLimit: Int { didSet { defaults.set(clipboardItemLimit, forKey: Keys.clipboardItemLimit) } }
    @Published var developerDiagnostics: Bool { didSet { defaults.set(developerDiagnostics, forKey: Keys.developerDiagnostics) } }
    @Published var eventTapLogging: Bool { didSet { defaults.set(eventTapLogging, forKey: Keys.eventTapLogging) } }
    @Published var selectedSection: String { didSet { defaults.set(selectedSection, forKey: Keys.selectedSection) } }

    init() {
        systemMonitoringEnabled = defaults.object(forKey: Keys.systemMonitoring) as? Bool ?? true
        windowManagerEnabled = defaults.object(forKey: Keys.windowManager) as? Bool ?? false
        clipboardHistoryEnabled = defaults.object(forKey: Keys.clipboardHistory) as? Bool ?? false
        keyboardCleaningEnabled = defaults.object(forKey: Keys.keyboardCleaning) as? Bool ?? false
        preventSleepEnabled = defaults.object(forKey: Keys.preventSleep) as? Bool ?? false
        brightness = defaults.object(forKey: Keys.brightness) as? Double ?? 0.65
        launchOnStart = defaults.object(forKey: Keys.launchOnStart) as? Bool ?? false
        automaticUpdates = defaults.object(forKey: Keys.automaticUpdates) as? Bool ?? true
        updateFrequency = defaults.string(forKey: Keys.updateFrequency) ?? "2s"
        internetPlanMbps = defaults.object(forKey: Keys.internetPlanMbps) as? Double ?? 100
        internetAutoDetect = defaults.object(forKey: Keys.internetAutoDetect) as? Bool ?? true
        animationSpeed = defaults.string(forKey: Keys.animationSpeed) ?? "Regular"
        listWidth = defaults.string(forKey: Keys.listWidth) ?? "Regular"
        itemPreviewSize = defaults.string(forKey: Keys.itemPreviewSize) ?? "Full"
        clipboardItemLimit = max(1, defaults.object(forKey: Keys.clipboardItemLimit) as? Int ?? 100)
        developerDiagnostics = defaults.object(forKey: Keys.developerDiagnostics) as? Bool ?? false
        eventTapLogging = defaults.object(forKey: Keys.eventTapLogging) as? Bool ?? false
        selectedSection = defaults.string(forKey: Keys.selectedSection) ?? "General"
    }

    private enum Keys {
        static let systemMonitoring = "Pulse.systemMonitoringEnabled"
        static let windowManager = "Pulse.windowManagerEnabled"
        static let clipboardHistory = "Pulse.clipboardHistoryEnabled"
        static let keyboardCleaning = "Pulse.keyboardCleaningEnabled"
        static let preventSleep = "Pulse.preventSleepEnabled"
        static let brightness = "Pulse.brightness"
        static let launchOnStart = "Pulse.launchOnStart"
        static let automaticUpdates = "Pulse.automaticUpdates"
        static let updateFrequency = "Pulse.updateFrequency"
        static let internetPlanMbps = "Pulse.internetPlanMbps"
        static let internetAutoDetect = "Pulse.internetAutoDetect"
        static let animationSpeed = "Pulse.animationSpeed"
        static let listWidth = "Pulse.listWidth"
        static let itemPreviewSize = "Pulse.itemPreviewSize"
        static let clipboardItemLimit = "Pulse.clipboardItemLimit"
        static let developerDiagnostics = "Pulse.developerDiagnostics"
        static let eventTapLogging = "Pulse.eventTapLogging"
        static let selectedSection = "Pulse.selectedSection"
    }
}
