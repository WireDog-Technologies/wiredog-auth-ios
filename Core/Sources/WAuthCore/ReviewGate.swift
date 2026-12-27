import Foundation

/// Decides when the app may ask for an App Store rating. It keeps only a few dates, on this device. Nothing is
/// sent anywhere, and nothing says which codes were used. The system also limits how often its own prompt shows.
public struct ReviewGate {
    struct State: Codable, Equatable {
        var firstUse: Date?
        /// The latest days the app was used, such as "2026-12-26".
        var days: [String] = []
        /// The last time a save failed.
        var lastProblem: Date?
        var askedVersion: String?
        var lastAsked: Date?
    }

    static let minAge: TimeInterval = 30 * 86_400
    /// Also how many are kept.
    static let minDays = 10
    static let calmAfterProblem: TimeInterval = 86_400
    static let minBetweenAsks: TimeInterval = 120 * 86_400
    private static let key = "reviewGate"

    private(set) var state: State
    private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        state = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
    }

    private mutating func update(_ change: (inout State) -> Void) {
        var new = state
        change(&new)
        guard new != state else { return }
        state = new
        if let data = try? JSONEncoder().encode(new) { defaults.set(data, forKey: Self.key) }
    }

    /// The person opened their codes. Copying isn't counted: many people read a code and type it elsewhere.
    public mutating func noteUse(_ now: Date = Date()) {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: now)
        let day = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        update {
            if $0.firstUse == nil { $0.firstUse = now }
            if !$0.days.contains(day) { $0.days = ($0.days + [day]).suffix(Self.minDays) }
        }
    }

    public mutating func noteProblem(_ now: Date = Date()) { update { $0.lastProblem = now } }

    public mutating func noteAsked(_ now: Date = Date(), version: String) {
        update { $0.askedVersion = version; $0.lastAsked = now }
    }

    /// True after a month and ten separate days of use, if nothing went wrong in the last day, and not twice for one
    /// version or within four months.
    public func shouldAsk(_ now: Date = Date(), version: String) -> Bool {
        func passed(_ time: TimeInterval, since date: Date?) -> Bool { date.map { now.timeIntervalSince($0) >= time } ?? true }
        return state.firstUse != nil && passed(Self.minAge, since: state.firstUse) && state.days.count >= Self.minDays
            && state.askedVersion != version
            && passed(Self.calmAfterProblem, since: state.lastProblem) && passed(Self.minBetweenAsks, since: state.lastAsked)
    }

    public mutating func reset() {
        state = State()
        defaults.removeObject(forKey: Self.key)
    }
}
