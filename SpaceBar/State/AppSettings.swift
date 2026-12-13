import Foundation
import Observation

enum PillStyle: String, CaseIterable, Identifiable {
    case solid
    case tinted

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .solid: "Solid"
        case .tinted: "Tinted"
        }
    }
}

@MainActor
@Observable
final class AppSettings {
    static let warningRange = 0.05 ... 0.60
    static let criticalRange = 0.02 ... 0.40
    static let staleDayRange = 1 ... 90

    var pillStyle: PillStyle {
        didSet { defaults.set(pillStyle.rawValue, forKey: "pillStyle") }
    }

    var showPercentageInPill: Bool {
        didSet { defaults.set(showPercentageInPill, forKey: "showPercentageInPill") }
    }

    var fullColorOnlyWhenCritical: Bool {
        didSet { defaults.set(fullColorOnlyWhenCritical, forKey: "fullColorOnlyWhenCritical") }
    }

    var staleDays: Int {
        didSet {
            let clamped = staleDays.clamped(to: Self.staleDayRange)
            if clamped != staleDays {
                staleDays = clamped
            }
            defaults.set(clamped, forKey: "staleDays")
        }
    }

    var rescanOnOpen: Bool {
        didSet { defaults.set(rescanOnOpen, forKey: "rescanOnOpen") }
    }

    var excludedIDs: Set<String> {
        didSet { defaults.set(excludedIDs.sorted(), forKey: "excludedIDs") }
    }

    var hasSeenPrimer: Bool {
        didSet { defaults.set(hasSeenPrimer, forKey: "hasSeenPrimer") }
    }

    private(set) var warningFraction: Double
    private(set) var criticalFraction: Double

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        pillStyle = defaults.string(forKey: "pillStyle").flatMap(PillStyle.init(rawValue:)) ?? .solid
        showPercentageInPill = defaults.bool(forKey: "showPercentageInPill")
        fullColorOnlyWhenCritical = defaults.bool(forKey: "fullColorOnlyWhenCritical")
        staleDays = (defaults.object(forKey: "staleDays") as? Int ?? 30).clamped(to: Self.staleDayRange)
        rescanOnOpen = defaults.object(forKey: "rescanOnOpen") as? Bool ?? true
        excludedIDs = Set(defaults.stringArray(forKey: "excludedIDs") ?? [])
        hasSeenPrimer = defaults.bool(forKey: "hasSeenPrimer")
        warningFraction = (defaults.object(forKey: "warningFraction") as? Double ?? 0.20).clamped(to: Self.warningRange)
        criticalFraction = (defaults.object(forKey: "criticalFraction") as? Double ?? 0.10)
            .clamped(to: Self.criticalRange)
        keepCriticalBelowWarning()
    }

    static func inMemory() -> AppSettings {
        let suite = "SpaceBar.inMemory"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        return AppSettings(defaults: defaults)
    }

    var staleInterval: TimeInterval {
        Double(staleDays) * RelativeAge.day
    }

    func level(forFreeFraction fraction: Double) -> DiskLevel {
        if fraction < criticalFraction {
            return .critical
        }
        return fraction < warningFraction ? .warning : .healthy
    }

    func setWarningFraction(_ value: Double) {
        warningFraction = value.clamped(to: Self.warningRange)
        keepCriticalBelowWarning()
    }

    func setCriticalFraction(_ value: Double) {
        criticalFraction = value.clamped(to: Self.criticalRange)
        keepCriticalBelowWarning()
    }

    func isIncluded(_ id: String) -> Bool {
        !excludedIDs.contains(id)
    }

    func setIncluded(_ included: Bool, _ id: String) {
        if included {
            excludedIDs.remove(id)
        } else {
            excludedIDs.insert(id)
        }
    }

    func resetToDefaults() {
        pillStyle = .solid
        showPercentageInPill = false
        fullColorOnlyWhenCritical = false
        staleDays = 30
        rescanOnOpen = true
        excludedIDs = []
        warningFraction = 0.20
        criticalFraction = 0.10
        keepCriticalBelowWarning()
    }

    private func keepCriticalBelowWarning() {
        if criticalFraction >= warningFraction {
            criticalFraction = max(Self.criticalRange.lowerBound, warningFraction - 0.02)
        }
        defaults.set(warningFraction, forKey: "warningFraction")
        defaults.set(criticalFraction, forKey: "criticalFraction")
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
