import SwiftUI

/// Weekly life-area goals: set target hours per area and see actual vs target.
/// Presented as a sheet; has its own NavigationStack.
struct WeeklyGoalsView: View {
    @ObservedObject private var goals = LifeAreaGoalsManager.shared
    @ObservedObject private var taskManager = TaskManager.shared
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.dismiss) private var dismiss

    @State private var weekOffset = 0
    @State private var editingArea: SunriseTheme.LifeArea?

    private var isHebrew: Bool { l10n.currentLanguage == .hebrew }

    private var shownDate: Date {
        LifeAreaWeek.calendar.date(byAdding: .weekOfYear, value: weekOffset, to: Date()) ?? Date()
    }

    var body: some View {
        let balance = goals.weeklyBalance(containing: shownDate)
        NavigationStack {
            ScrollView {
                VStack(spacing: SunriseTheme.Spacing.gap) {
                    weekHeader(balance)
                    summaryCard(balance)
                    ForEach(balance.areas) { row in
                        Button { editingArea = row.area } label: {
                            AreaGoalRow(balance: row)
                        }
                        .buttonStyle(.plain)
                    }
                    Text(isHebrew
                         ? "שעות בפועל = משימות שבוצעו ותויגו בתחום, לפי משך או שעת התחלה וסיום."
                         : "Actual = done tasks tagged with the area, using their duration or start and end time.")
                        .font(SunriseTheme.Typography.caption)
                        .foregroundColor(SunriseTheme.Colors.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 4)
                    if let error = goals.syncError {
                        Text((isHebrew ? "לא נשמר בשרת: " : "Not saved to the server: ") + error)
                            .font(SunriseTheme.Typography.caption)
                            .foregroundColor(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(SunriseTheme.Spacing.screen)
            }
            .background(SunriseTheme.Colors.background.ignoresSafeArea())
            .navigationTitle(isHebrew ? "יעדים שבועיים" : "Weekly goals")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(isHebrew ? "סיום" : "Done") { dismiss() }
                }
            }
            .sheet(item: $editingArea) { area in
                TargetEditor(area: area, current: goals.targets[area]) { hours in
                    Task { await goals.setTarget(hours, for: area) }
                }
                .presentationDetents([.height(300)])
            }
            .task {
                await goals.fetchGoals()
            }
            .refreshable {
                await taskManager.fetchTasks()
                await goals.fetchGoals()
            }
        }
        .tint(SunriseTheme.Colors.accent)
        .environment(\.layoutDirection, l10n.currentLanguage.isRTL ? .rightToLeft : .leftToRight)
    }

    private func weekHeader(_ balance: WeeklyBalance) -> some View {
        HStack {
            Button { weekOffset -= 1 } label: { Image(systemName: "chevron.backward") }
            Spacer()
            Text(weekTitle(balance.weekStart))
                .font(SunriseTheme.Typography.bodyEmphasized)
                .foregroundColor(SunriseTheme.Colors.textPrimary)
            Spacer()
            Button { weekOffset += 1 } label: { Image(systemName: "chevron.forward") }
        }
        .font(.system(size: 17, weight: .semibold))
        .padding(.bottom, 4)
    }

    private func summaryCard(_ balance: WeeklyBalance) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(Self.hours(balance.totalActualHours))
                .font(SunriseTheme.Typography.hourNumber(size: 44))
                .foregroundColor(SunriseTheme.Colors.textPrimary)
            if balance.totalTargetHours > 0 {
                Text("/ " + Self.hours(balance.totalTargetHours) + (isHebrew ? " ש׳" : "h"))
                    .font(SunriseTheme.Typography.title)
                    .foregroundColor(SunriseTheme.Colors.textSecondary)
            } else {
                Text(isHebrew ? "שעות השבוע" : "hours this week")
                    .font(SunriseTheme.Typography.body)
                    .foregroundColor(SunriseTheme.Colors.textSecondary)
            }
            Spacer()
        }
        .padding(SunriseTheme.Spacing.card)
        .sunriseCard()
    }

    private func weekTitle(_ start: Date) -> String {
        if weekOffset == 0 { return isHebrew ? "השבוע" : "This week" }
        let end = LifeAreaWeek.calendar.date(byAdding: .day, value: 6, to: start) ?? start
        let f = DateFormatter()
        f.locale = Locale(identifier: isHebrew ? "he_IL" : "en_US")
        f.setLocalizedDateFormatFromTemplate("d MMM")
        return "\(f.string(from: start)) – \(f.string(from: end))"
    }

    /// "4", "2.5"
    static func hours(_ value: Double) -> String {
        let rounded = (value * 2).rounded() / 2
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
    }
}

// MARK: - Row

private struct AreaGoalRow: View {
    let balance: AreaBalance
    @ObservedObject private var l10n = L10n.shared

    private var isHebrew: Bool { l10n.currentLanguage == .hebrew }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: SunriseTheme.Spacing.gap) {
                AreaLabel(area: balance.area, size: 36)
                Text(balance.area.localizedName)
                    .font(SunriseTheme.Typography.bodyEmphasized)
                    .foregroundColor(SunriseTheme.Colors.textPrimary)
                Spacer()
                Text(hoursText)
                    .font(SunriseTheme.Typography.body)
                    .monospacedDigit()
                    .foregroundColor(SunriseTheme.Colors.textSecondary)
            }
            ProgressTrack(
                done: balance.actualHours,
                planned: balance.plannedHours,
                target: balance.targetHours,
                color: balance.area.color
            )
            if balance.plannedHours > 0 {
                Text((isHebrew ? "מתוכנן עוד " : "Planned: ") + WeeklyGoalsView.hours(balance.plannedHours) + (isHebrew ? " ש׳" : "h"))
                    .font(SunriseTheme.Typography.caption)
                    .foregroundColor(SunriseTheme.Colors.textSecondary)
            }
        }
        .padding(SunriseTheme.Spacing.card)
        .sunriseCard()
        .contentShape(Rectangle())
    }

    private var hoursText: String {
        let unit = isHebrew ? " ש׳" : "h"
        let actual = WeeklyGoalsView.hours(balance.actualHours)
        guard let target = balance.targetHours else {
            return actual + unit + (isHebrew ? " · הגדר יעד" : " · set target")
        }
        return "\(actual) / \(WeeklyGoalsView.hours(target))\(unit)"
    }
}

/// Bar: solid = done, faint = planned, full width = target.
private struct ProgressTrack: View {
    let done: Double
    let planned: Double
    let target: Double?
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let scale = max(target ?? 0, done + planned, 1)
            let doneW = geo.size.width * min(done / scale, 1)
            let plannedW = geo.size.width * min((done + planned) / scale, 1)
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.12))
                Capsule().fill(color.opacity(0.35)).frame(width: plannedW)
                Capsule().fill(color).frame(width: doneW)
            }
        }
        .frame(height: 8)
        .opacity(target == nil && done == 0 && planned == 0 ? 0.5 : 1)
    }
}

// MARK: - Target editor

private struct TargetEditor: View {
    let area: SunriseTheme.LifeArea
    let onSave: (Double?) -> Void
    @State private var hours: Double
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var l10n = L10n.shared

    init(area: SunriseTheme.LifeArea, current: Double?, onSave: @escaping (Double?) -> Void) {
        self.area = area
        self.onSave = onSave
        _hours = State(initialValue: current ?? 0)
    }

    private var isHebrew: Bool { l10n.currentLanguage == .hebrew }

    var body: some View {
        VStack(spacing: 20) {
            HStack(spacing: SunriseTheme.Spacing.gap) {
                AreaLabel(area: area, size: 40)
                Text(area.localizedName)
                    .font(SunriseTheme.Typography.title)
                Spacer()
            }
            Text(isHebrew ? "יעד שעות לשבוע" : "Target hours per week")
                .font(SunriseTheme.Typography.caption)
                .foregroundColor(SunriseTheme.Colors.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                Button { hours = max(0, hours - 0.5) } label: { Image(systemName: "minus.circle.fill") }
                Spacer()
                Text(hours == 0 ? (isHebrew ? "ללא יעד" : "No target") : WeeklyGoalsView.hours(hours) + (isHebrew ? " ש׳" : "h"))
                    .font(SunriseTheme.Typography.hourNumber(size: 40))
                    .monospacedDigit()
                Spacer()
                Button { hours = min(80, hours + 0.5) } label: { Image(systemName: "plus.circle.fill") }
            }
            .font(.system(size: 34))
            .foregroundStyle(area.color)
            Button {
                onSave(hours == 0 ? nil : hours)
                dismiss()
            } label: {
                Text(isHebrew ? "שמור" : "Save")
                    .font(SunriseTheme.Typography.bodyEmphasized)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(SunriseTheme.Colors.accent, in: RoundedRectangle(cornerRadius: SunriseTheme.CornerRadius.button, style: .continuous))
                    .foregroundColor(.white)
            }
        }
        .padding(SunriseTheme.Spacing.screen)
        .environment(\.layoutDirection, l10n.currentLanguage.isRTL ? .rightToLeft : .leftToRight)
    }
}

// MARK: - Area picker (used by the new-task sheet and task detail)

/// Menu-style picker for a task's life area. nil = no area.
struct LifeAreaPicker: View {
    @Binding var selection: SunriseTheme.LifeArea?
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        Picker(l10n.currentLanguage == .hebrew ? "תחום חיים" : "Life area", selection: $selection) {
            Text(l10n.currentLanguage == .hebrew ? "ללא" : "None").tag(SunriseTheme.LifeArea?.none)
            ForEach(SunriseTheme.LifeArea.allCases) { area in
                Text(area.localizedName).tag(SunriseTheme.LifeArea?.some(area))
            }
        }
    }
}

#Preview {
    WeeklyGoalsView()
}
