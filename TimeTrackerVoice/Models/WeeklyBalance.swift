import Foundation

// MARK: - Life areas: database keys and names

extension SunriseTheme.LifeArea: Identifiable {
    var id: String { key }

    /// Stable value stored in `tasks.life_area` and `life_area_goals.area`.
    /// Never change these: they are shared with the web app.
    var key: String {
        switch self {
        case .sport: return "sport"
        case .learning: return "learning"
        case .hobbies: return "hobbies"
        case .wife: return "wife"
        case .kidsFamily: return "kids_family"
        case .friends: return "friends"
        }
    }

    init?(key: String?) {
        guard let key, let area = Self.allCases.first(where: { $0.key == key }) else { return nil }
        self = area
    }

    /// GUESS: Hebrew names. Dan can rename them.
    var localizedName: String {
        let he = L10n.shared.currentLanguage == .hebrew
        switch self {
        case .sport: return he ? "ספורט" : "Sport"
        case .learning: return he ? "למידה" : "Learning"
        case .hobbies: return he ? "תחביבים" : "Hobbies"
        case .wife: return he ? "אשתי" : "Wife"
        case .kidsFamily: return he ? "ילדים ומשפחה" : "Kids & family"
        case .friends: return he ? "חברים" : "Friends"
        }
    }
}

// MARK: - Weekly balance (what the goals and balance screens show)

struct AreaBalance: Identifiable, Equatable {
    let area: SunriseTheme.LifeArea
    /// Hours from done tasks tagged with this area in the week.
    var actualHours: Double
    /// Weekly target, nil when Dan hasn't set one.
    var targetHours: Double?
    /// Hours from tagged tasks in the week that aren't done yet (todo / in progress).
    var plannedHours: Double

    var id: String { area.key }

    /// 0...1+ share of the target reached, nil without a target.
    var progress: Double? {
        guard let targetHours, targetHours > 0 else { return nil }
        return actualHours / targetHours
    }
}

struct WeeklyBalance: Equatable {
    let weekStart: Date
    /// Always one entry per area, in `LifeArea.allCases` order.
    var areas: [AreaBalance]

    var totalActualHours: Double { areas.reduce(0) { $0 + $1.actualHours } }
    var totalTargetHours: Double { areas.reduce(0) { $0 + ($1.targetHours ?? 0) } }
}

// MARK: - Supabase row

/// One row of `life_area_goals`: a weekly hour target for one area,
/// applied to every week.
struct LifeAreaGoalRow: Codable {
    var userId: String?
    var area: String
    var weeklyTargetHours: Double

    enum CodingKeys: String, CodingKey {
        case area
        case userId = "user_id"
        case weeklyTargetHours = "weekly_target_hours"
    }
}

// MARK: - Week math

enum LifeAreaWeek {
    /// GUESS: weeks start on Sunday (Israel). Change here if Dan prefers Monday.
    static let firstWeekday = 1

    static var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = firstWeekday
        cal.timeZone = .current
        return cal
    }

    static func start(of date: Date) -> Date {
        let cal = calendar
        let comps = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return cal.date(from: comps) ?? cal.startOfDay(for: date)
    }

    /// The 7 YYYY-MM-DD strings of the week that starts at `weekStart`.
    static func dayStrings(from weekStart: Date) -> Set<String> {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = calendar
        f.dateFormat = "yyyy-MM-dd"
        return Set((0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: weekStart) }.map(f.string(from:)))
    }

    /// Minutes a task counts toward its area: explicit duration, else end minus start, else 0.
    static func minutes(for task: TaskItem) -> Int {
        if let d = task.durationMinutes, d > 0 { return d }
        guard let s = task.startTime.flatMap(clockMinutes), let e = task.endTime.flatMap(clockMinutes), e > s else { return 0 }
        return e - s
    }

    /// "HH:MM" or "HH:MM:SS" to minutes after midnight.
    static func clockMinutes(_ text: String) -> Int? {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard parts.count >= 2 else { return nil }
        return parts[0] * 60 + parts[1]
    }
}

enum LifeAreaDuration {
    /// 90 -> "1h 30m" / "1:30 ש׳"
    static func text(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if L10n.shared.currentLanguage == .hebrew {
            return m == 0 ? "\(h) ש׳" : (h == 0 ? "\(m) דק׳" : String(format: "%d:%02d ש׳", h, m))
        }
        if h == 0 { return "\(m)m" }
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }
}
