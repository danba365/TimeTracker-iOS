import SwiftUI

// MARK: - This Week's Balance
// The weekly balance screen, built on the "Sunrise with the Stones" design
// system (BalanceStone, AreaLabel, SunriseTheme) and the life-area goals model
// (WeeklyBalance / AreaBalance from LifeAreaGoalsManager).
//
// Lines marked `GUESS:` are design or product decisions made without a spec.

// MARK: - Balance helpers

extension WeeklyBalance {
    var isEmpty: Bool { totalActualHours == 0 }
    var hasTargets: Bool { areas.contains { $0.targetHours != nil } }

    /// GUESS: "balanced" means every area with a goal reached at least 60% of it.
    static let balancedThreshold = 0.6

    var isBalanced: Bool {
        areas.allSatisfy { ($0.progress ?? 1) >= Self.balancedThreshold }
    }

    /// The area furthest behind its goal (lowest progress), if any is behind.
    var mostNeglected: AreaBalance? {
        areas
            .filter { ($0.progress ?? 1) < Self.balancedThreshold }
            .min { ($0.progress ?? 1) < ($1.progress ?? 1) }
    }

    /// Hours in `SunriseTheme.LifeArea.allCases` order, as `BalanceStone` expects.
    var stoneHours: [CGFloat] {
        SunriseTheme.LifeArea.allCases.map { area in
            CGFloat(areas.first { $0.area == area }?.actualHours ?? 0)
        }
    }

    var stoneState: BalanceStone.State {
        if isEmpty { return .empty }
        return isBalanced ? .balanced(stoneHours) : .offBalance(stoneHours)
    }
}

// MARK: - Screen

/// Presented as a sheet; has its own NavigationStack.
struct WeeklyBalanceView: View {
    @ObservedObject private var goals = LifeAreaGoalsManager.shared
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.dismiss) private var dismiss

    /// Previews pass fixed data; the app leaves this nil and reads the goals manager.
    var previewBalance: WeeklyBalance?

    @State private var weekOffset = 0
    @State private var showingGoals = false

    private var isHebrew: Bool { l10n.currentLanguage == .hebrew }
    private var isCurrentWeek: Bool { weekOffset == 0 }

    private var shownDate: Date {
        LifeAreaWeek.calendar.date(byAdding: .weekOfYear, value: weekOffset, to: Date()) ?? Date()
    }

    var body: some View {
        let balance = previewBalance ?? goals.weeklyBalance(containing: shownDate)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: SunriseTheme.Spacing.lg) {
                    header(balance)
                    heroCard(balance)
                    if !balance.hasTargets {
                        setGoalsCard
                    } else if !balance.isEmpty, let neglected = balance.mostNeglected {
                        nudgeCard(for: neglected)
                    }
                    areasCard(balance)
                }
                .padding(.horizontal, SunriseTheme.Spacing.screen)
                .padding(.top, SunriseTheme.Spacing.xs)
                .padding(.bottom, SunriseTheme.Spacing.xl)
            }
            .background(SunriseTheme.Colors.background.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showingGoals = true } label: {
                        Text(isHebrew ? "יעדים" : "Goals")
                    }
                    .tint(SunriseTheme.Colors.accent)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(isHebrew ? "סיום" : "Done") { dismiss() }
                        .tint(SunriseTheme.Colors.accent)
                }
            }
            .sheet(isPresented: $showingGoals) {
                WeeklyGoalsView()
            }
        }
        .environment(\.layoutDirection, l10n.currentLanguage.isRTL ? .rightToLeft : .leftToRight)
        .task {
            guard previewBalance == nil else { return }
            await goals.fetchGoals()
        }
    }

    // MARK: Header with week navigation

    private func header(_ balance: WeeklyBalance) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titleText)
                .font(SunriseTheme.Typography.largeTitle)
                .foregroundColor(SunriseTheme.Colors.textPrimary)

            // GUESS: simple prev/next week chevrons; no going past the current week.
            HStack(spacing: SunriseTheme.Spacing.sm) {
                weekButton(systemName: "chevron.backward", delta: -1, enabled: true)
                Text(weekRangeText(balance.weekStart))
                    .font(SunriseTheme.Typography.caption)
                    .foregroundColor(SunriseTheme.Colors.textSecondary)
                weekButton(systemName: "chevron.forward", delta: 1, enabled: !isCurrentWeek)
                Spacer()
            }
        }
    }

    private var titleText: String {
        if isCurrentWeek { return isHebrew ? "האיזון של השבוע" : "This week's balance" }
        return isHebrew ? "האיזון של השבוע ההוא" : "That week's balance"
    }

    private func weekButton(systemName: String, delta: Int, enabled: Bool) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.25)) { weekOffset += delta }
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 28, height: 28)
                .foregroundColor(enabled ? SunriseTheme.Colors.accent : SunriseTheme.Colors.textSecondary.opacity(0.4))
        }
        .disabled(!enabled)
        .accessibilityLabel(delta < 0
            ? (isHebrew ? "שבוע קודם" : "Previous week")
            : (isHebrew ? "שבוע הבא" : "Next week"))
    }

    private func weekRangeText(_ weekStart: Date) -> String {
        let end = LifeAreaWeek.calendar.date(byAdding: .day, value: 6, to: weekStart) ?? weekStart
        let f = DateFormatter()
        f.locale = Locale(identifier: isHebrew ? "he_IL" : "en_US")
        f.setLocalizedDateFormatFromTemplate("MMMd")
        return "\(f.string(from: weekStart)) – \(f.string(from: end))"
    }

    // MARK: Hero: stones + total + verdict

    private func heroCard(_ balance: WeeklyBalance) -> some View {
        VStack(spacing: SunriseTheme.Spacing.md) {
            BalanceStone(state: balance.stoneState, size: 200)
                // GUESS: tilt the pile a little when the week is off balance.
                .rotationEffect(.degrees(balance.isBalanced || balance.isEmpty ? 0 : -6))
                .animation(.spring(response: 0.5, dampingFraction: 0.7), value: balance)
                .accessibilityHidden(true)

            if balance.isEmpty {
                Text(isHebrew ? "עוד לא נרשמו שעות השבוע" : "No time logged yet this week")
                    .font(SunriseTheme.Typography.title)
                    .foregroundColor(SunriseTheme.Colors.textPrimary)
                    .multilineTextAlignment(.center)
                Text(isHebrew
                     ? "סמן משימה מתויגת כבוצעה כדי להניח אבן."
                     : "Mark a tagged task done to place a stone.")
                    .font(SunriseTheme.Typography.body)
                    .foregroundColor(SunriseTheme.Colors.textSecondary)
                    .multilineTextAlignment(.center)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(formatHours(balance.totalActualHours))
                        .font(SunriseTheme.Typography.hourNumber(size: 56))
                        .foregroundColor(SunriseTheme.Colors.textPrimary)
                    Text(balance.totalTargetHours > 0
                         ? "/ \(formatHours(balance.totalTargetHours))\(hourUnit)"
                         : hourUnit)
                        .font(SunriseTheme.Typography.title)
                        .foregroundColor(SunriseTheme.Colors.textSecondary)
                }
                .accessibilityElement(children: .combine)

                if balance.hasTargets {
                    let color = balance.isBalanced ? SunriseTheme.LifeArea.hobbies.color : SunriseTheme.Colors.accent
                    // GUESS: copy tone. Warm and short, never guilt-tripping.
                    Text(balance.isBalanced
                         ? (isHebrew ? "שבוע מאוזן" : "A balanced week")
                         : (isHebrew ? "קצת לא מאוזן" : "A little off balance"))
                        .font(SunriseTheme.Typography.bodyEmphasized)
                        .foregroundColor(color)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(color.opacity(0.12)))
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, SunriseTheme.Spacing.lg)
        .padding(.horizontal, SunriseTheme.Spacing.card)
        .sunriseCard()
    }

    // MARK: Nudge for the most neglected area

    private func nudgeCard(for item: AreaBalance) -> some View {
        let left = max(0, (item.targetHours ?? 0) - item.actualHours)
        return HStack(spacing: SunriseTheme.Spacing.md) {
            AreaLabel(area: item.area, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(isHebrew
                     ? "\(item.area.localizedName) קיבלו מעט זמן השבוע"
                     : "\(item.area.localizedName) got little time this week")
                    .font(SunriseTheme.Typography.bodyEmphasized)
                    .foregroundColor(SunriseTheme.Colors.textPrimary)
                Text(isHebrew
                     ? "עוד \(formatHours(left)) שעות כדי להגיע ליעד"
                     : "\(formatHours(left))h to go to reach your goal")
                    .font(SunriseTheme.Typography.caption)
                    .foregroundColor(SunriseTheme.Colors.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(SunriseTheme.Spacing.card)
        .background(
            RoundedRectangle(cornerRadius: SunriseTheme.CornerRadius.card, style: .continuous)
                .fill(item.area.color.opacity(0.10))
        )
    }

    // MARK: Prompt when no goals are set

    private var setGoalsCard: some View {
        Button { showingGoals = true } label: {
            HStack(spacing: SunriseTheme.Spacing.md) {
                Image(systemName: "target")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(SunriseTheme.Colors.accent)
                    .frame(width: 40, height: 40)
                    .background(
                        RoundedRectangle(cornerRadius: SunriseTheme.CornerRadius.tile, style: .continuous)
                            .fill(SunriseTheme.Colors.accent.opacity(0.12))
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text(isHebrew ? "הגדר יעדים שבועיים" : "Set your weekly goals")
                        .font(SunriseTheme.Typography.bodyEmphasized)
                        .foregroundColor(SunriseTheme.Colors.textPrimary)
                    Text(isHebrew
                         ? "כמה שעות תרצה לכל תחום בשבוע?"
                         : "How many hours a week do you want for each area?")
                        .font(SunriseTheme.Typography.caption)
                        .foregroundColor(SunriseTheme.Colors.textSecondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(SunriseTheme.Colors.textSecondary)
            }
            .padding(SunriseTheme.Spacing.card)
            .sunriseCard()
        }
        .buttonStyle(.plain)
    }

    // MARK: Per-area rows

    private func areasCard(_ balance: WeeklyBalance) -> some View {
        VStack(alignment: .leading, spacing: SunriseTheme.Spacing.md) {
            Text(isHebrew ? "לאן הלך הזמן" : "Where your time went")
                .font(SunriseTheme.Typography.title)
                .foregroundColor(SunriseTheme.Colors.textPrimary)

            // GUESS: fixed area order (matches the stones), not sorted by gap.
            ForEach(balance.areas) { item in
                AreaBalanceRow(item: item, unit: hourUnit)
            }
        }
        .padding(SunriseTheme.Spacing.card + 4)
        .sunriseCard()
    }

    private var hourUnit: String { isHebrew ? " ש׳" : "h" }
}

// MARK: - Area row

private struct AreaBalanceRow: View {
    let item: AreaBalance
    let unit: String

    var body: some View {
        HStack(spacing: SunriseTheme.Spacing.md) {
            AreaLabel(area: item.area, size: 36)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.area.localizedName)
                        .font(SunriseTheme.Typography.bodyEmphasized)
                        .foregroundColor(SunriseTheme.Colors.textPrimary)
                    Spacer()
                    Text(hoursText)
                        .font(SunriseTheme.Typography.caption.monospacedDigit())
                        .foregroundColor(SunriseTheme.Colors.textSecondary)
                }
                progressBar
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.area.localizedName), \(hoursText)")
    }

    private var hoursText: String {
        if let target = item.targetHours {
            return "\(formatHours(item.actualHours)) / \(formatHours(target))\(unit)"
        }
        return "\(formatHours(item.actualHours))\(unit)"
    }

    /// Done hours in the area color; planned (not done yet) hours as a paler segment after it.
    private var progressBar: some View {
        GeometryReader { geo in
            let scale = item.targetHours.flatMap { $0 > 0 ? $0 : nil }
                ?? max(item.actualHours + item.plannedHours, 1)
            let done = min(1, item.actualHours / scale)
            let planned = min(1 - done, item.plannedHours / scale)
            ZStack(alignment: .leading) {
                Capsule().fill(item.area.color.opacity(0.15))
                Capsule()
                    .fill(item.area.color.opacity(0.35))
                    .frame(width: geo.size.width * (done + planned))
                Capsule()
                    .fill(item.area.color)
                    .frame(width: max(done > 0 ? 6 : 0, geo.size.width * done))
            }
        }
        .frame(height: 8)
        .animation(.easeOut(duration: 0.4), value: item.actualHours)
    }
}

// MARK: - Formatting

/// 3 -> "3", 3.5 -> "3.5"
private func formatHours(_ h: Double) -> String {
    let r = (h * 10).rounded() / 10
    return r == r.rounded() ? String(Int(r)) : String(format: "%.1f", r)
}

// MARK: - Previews

private extension WeeklyBalance {
    static func preview(_ rows: [(Double, Double?, Double)]) -> WeeklyBalance {
        WeeklyBalance(
            weekStart: LifeAreaWeek.start(of: Date()),
            areas: zip(SunriseTheme.LifeArea.allCases, rows).map { area, r in
                AreaBalance(area: area, actualHours: r.0, targetHours: r.1, plannedHours: r.2)
            }
        )
    }
}

#Preview("Off balance") {
    WeeklyBalanceView(previewBalance: .preview([(3.5, 4, 0), (5, 5, 0), (1, 3, 1), (9, 10, 0), (12, 12, 0), (0.5, 3, 2)]))
}

#Preview("Balanced") {
    WeeklyBalanceView(previewBalance: .preview([(3.5, 4, 0), (4.5, 5, 0), (2.5, 3, 0), (9, 10, 0), (11, 12, 0), (3, 3, 0)]))
}

#Preview("No goals yet") {
    WeeklyBalanceView(previewBalance: .preview([(2, nil, 0), (4, nil, 0), (0, nil, 0), (6, nil, 0), (8, nil, 0), (1, nil, 0)]))
}

#Preview("Empty week") {
    WeeklyBalanceView(previewBalance: .preview(Array(repeating: (0.0, Optional(4.0), 0.0), count: 6)))
}
