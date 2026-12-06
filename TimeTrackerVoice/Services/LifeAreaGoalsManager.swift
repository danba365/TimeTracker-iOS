import Foundation
import Combine

/// Weekly hour targets per life area (Supabase `life_area_goals`) and the
/// actual-vs-target numbers worked out from tagged tasks.
@MainActor
final class LifeAreaGoalsManager: ObservableObject {
    static let shared = LifeAreaGoalsManager()

    /// Target hours per week for each area that has one.
    @Published private(set) var targets: [SunriseTheme.LifeArea: Double] = [:]
    /// Set when the server can't be reached or the migration hasn't run yet.
    @Published private(set) var syncError: String?

    private let cacheKey = "cached_life_area_goals"
    private var taskObserver: AnyCancellable?

    private init() {
        loadCache()
        // Re-publish when tasks change so screens using weeklyBalance() refresh.
        taskObserver = TaskManager.shared.$tasks
            .sink { [weak self] _ in self?.objectWillChange.send() }
    }

    // MARK: - Balance

    func weeklyBalance(containing date: Date = Date()) -> WeeklyBalance {
        let weekStart = LifeAreaWeek.start(of: date)
        let days = LifeAreaWeek.dayStrings(from: weekStart)
        var done: [SunriseTheme.LifeArea: Int] = [:]
        var planned: [SunriseTheme.LifeArea: Int] = [:]

        for task in TaskManager.shared.tasks where days.contains(task.date) {
            guard let area = task.lifeArea else { continue }
            let minutes = LifeAreaWeek.minutes(for: task)
            switch task.status {
            case .done: done[area, default: 0] += minutes
            case .todo, .inProgress: planned[area, default: 0] += minutes
            case .missed: break
            }
        }

        let areas = SunriseTheme.LifeArea.allCases.map { area in
            AreaBalance(
                area: area,
                actualHours: Double(done[area] ?? 0) / 60,
                targetHours: targets[area],
                plannedHours: Double(planned[area] ?? 0) / 60
            )
        }
        return WeeklyBalance(weekStart: weekStart, areas: areas)
    }

    // MARK: - Sync

    func fetchGoals() async {
        guard let userId = AuthManager.shared.currentUser?.id,
              let url = URL(string: "\(Config.supabaseURL)/rest/v1/life_area_goals?user_id=eq.\(userId)&select=user_id,area,weekly_target_hours")
        else { return }
        do {
            let (data, http) = try await SupabaseRequest.send(url)
            guard http.statusCode == 200 else {
                syncError = Self.message(from: data) ?? "HTTP \(http.statusCode)"
                return
            }
            let rows = try JSONDecoder().decode([LifeAreaGoalRow].self, from: data)
            var next: [SunriseTheme.LifeArea: Double] = [:]
            for row in rows {
                if let area = SunriseTheme.LifeArea(key: row.area), row.weeklyTargetHours > 0 {
                    next[area] = row.weeklyTargetHours
                }
            }
            targets = next
            syncError = nil
            saveCache()
        } catch {
            syncError = error.localizedDescription
        }
    }

    /// Sets (or clears, with nil or 0) the weekly target for one area.
    /// Updates the screen at once and saves to Supabase in the background.
    func setTarget(_ hours: Double?, for area: SunriseTheme.LifeArea) async {
        let value = max(0, hours ?? 0)
        targets[area] = value > 0 ? value : nil
        saveCache()

        guard let userId = AuthManager.shared.currentUser?.id,
              let url = URL(string: "\(Config.supabaseURL)/rest/v1/life_area_goals?on_conflict=user_id,area")
        else { return }
        let row: [String: Any] = ["user_id": userId, "area": area.key, "weekly_target_hours": value]
        do {
            let (data, http) = try await SupabaseRequest.send(
                url, method: "POST", json: [row],
                extraHeaders: ["Prefer": "resolution=merge-duplicates,return=minimal"]
            )
            if (200..<300).contains(http.statusCode) {
                syncError = nil
            } else {
                syncError = Self.message(from: data) ?? "HTTP \(http.statusCode)"
            }
        } catch {
            syncError = error.localizedDescription
        }
    }

    func clearCache() {
        UserDefaults.standard.removeObject(forKey: cacheKey)
        targets = [:]
    }

    // MARK: - Cache

    private func loadCache() {
        guard let dict = UserDefaults.standard.dictionary(forKey: cacheKey) as? [String: Double] else { return }
        targets = Dictionary(uniqueKeysWithValues: dict.compactMap { key, value in
            SunriseTheme.LifeArea(key: key).map { ($0, value) }
        })
    }

    private func saveCache() {
        let dict = Dictionary(uniqueKeysWithValues: targets.map { ($0.key.key, $0.value) })
        UserDefaults.standard.set(dict, forKey: cacheKey)
    }

    private static func message(from data: Data) -> String? {
        (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["message"] as? String
    }
}
