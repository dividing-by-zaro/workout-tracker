import SwiftUI

struct MeltHistoryScreen: View {
    let model: HistoryScreenModel

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if model.months.isEmpty {
                        MeltWordmark(text: "History", width: proxy.size.width - 44, lineLimit: 1)
                        Text("Finish a workout and it shows up here.")
                            .font(DesignSystem.Typography.sans(17, weight: .semibold))
                            .foregroundStyle(DesignSystem.Colors.ink3)
                            .padding(.top, 20)
                    }
                    ForEach(model.months) { month in
                        header(month, width: proxy.size.width - 44)
                        ForEach(month.workouts) { row($0) }
                        Color.clear.frame(height: 48)
                    }
                    Color.clear.frame(height: DesignSystem.Spacing.tabBarClearance - 48)
                }
                .padding(.horizontal, 22)
                .padding(.top, 14)
            }
        }
        .background(MeltBackground())
    }

    private func header(_ month: HistoryScreenModel.Month, width: CGFloat) -> some View {
        let isThisYear = Calendar.current.isDate(month.id, equalTo: .now, toGranularity: .year)
        let count = "\(month.workouts.count) workout\(month.workouts.count == 1 ? "" : "s")"
        return VStack(alignment: .leading, spacing: 0) {
            MeltWordmark(text: month.id.formatted(.dateTime.month(.wide)), width: width, lineLimit: 1, maxFontSize: 104)
            MeltCalendar(month: month.id, workouts: month.workouts.map(\.date))
                .padding(.top, 24)
            Text(isThisYear ? count : "\(count) in \(month.id.formatted(.dateTime.year()))")
                .font(DesignSystem.Typography.sans(20, weight: .semibold))
                .foregroundStyle(DesignSystem.Colors.ink)
                .padding(.top, 22)
                .padding(.bottom, 8)
        }
    }

    private func row(_ workout: HistoryScreenModel.Item) -> some View {
        Button(action: workout.open) {
            HStack(spacing: 14) {
                Text(workout.date, format: .dateTime.day())
                    .font(.custom(ThemeTokens.melt.fonts.numeral, fixedSize: 38))
                    .tracking(-1.5)
                    .foregroundStyle(DesignSystem.Colors.accent)
                    .fixedSize()
                    .frame(width: 54)
                VStack(alignment: .leading, spacing: 2) {
                    Text(workout.name)
                        .font(DesignSystem.Typography.sans(25, weight: .bold))
                        .tracking(-1)
                        .foregroundStyle(DesignSystem.Colors.ink)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .multilineTextAlignment(.leading)
                    Text(workout.date, format: .dateTime.weekday(.wide))
                        .font(DesignSystem.Typography.sans(15, weight: .semibold))
                        .foregroundStyle(DesignSystem.Colors.ink3)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 0) {
                    ForEach(workout.stats(), id: \.self) { Text($0) }
                }
                .font(DesignSystem.Typography.number(16, weight: .semibold))
                .foregroundStyle(DesignSystem.Colors.ink3)
                .fixedSize()
            }
            .frame(minHeight: 72)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .contextMenu {
            Button("Edit", systemImage: DesignSystem.Icon.edit, action: workout.edit)
            Button("Delete", systemImage: DesignSystem.Icon.delete, role: .destructive, action: workout.delete)
        }
    }
}

/// A month in which training days are drops. Days in a row melt together.
private struct MeltCalendar: View {
    let month: Date
    let workouts: [Date]
    private let rowHeight: CGFloat = 46

    var body: some View {
        let calendar = Calendar.current
        let dayCount = calendar.range(of: .day, in: .month, for: month)?.count ?? 30
        let lead = (calendar.component(.weekday, from: month) - calendar.firstWeekday + 7) % 7
        let trained = Set(workouts.map { calendar.component(.day, from: $0) })
        let weekdays = (0..<7).map { calendar.veryShortWeekdaySymbols[($0 + calendar.firstWeekday - 1) % 7] }

        VStack(spacing: 4) {
            HStack(spacing: 0) {
                ForEach(Array(weekdays.enumerated()), id: \.offset) { _, day in
                    Text(day).frame(maxWidth: .infinity)
                }
            }
            .font(DesignSystem.Typography.caption)
            .foregroundStyle(DesignSystem.Colors.ink3)

            VStack(spacing: 0) {
                ForEach(0..<(lead + dayCount + 6) / 7, id: \.self) { week in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { column in
                            let day = week * 7 + column - lead + 1
                            Text(1...dayCount ~= day ? "\(day)" : " ")
                                .font(DesignSystem.Typography.number(17, weight: trained.contains(day) ? .bold : .medium))
                                .foregroundStyle(trained.contains(day) ? DesignSystem.Colors.onAccent : DesignSystem.Colors.ink3)
                                .frame(maxWidth: .infinity, minHeight: rowHeight)
                        }
                    }
                }
            }
            .background {
                CalendarDrops(days: trained, lead: lead, rowHeight: rowHeight).fill(DesignSystem.Colors.accent)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Workouts on the " + trained.sorted().map(\.ordinalString).formatted(.list(type: .and)))
    }
}

private struct CalendarDrops: Shape {
    let days: Set<Int>
    let lead: Int
    let rowHeight: CGFloat

    func path(in rect: CGRect) -> Path {
        let step = rect.width / 7, radius: CGFloat = 20
        var path = Path()
        for day in days {
            let slot = day + lead - 1
            let center = CGPoint(x: step * (CGFloat(slot % 7) + 0.5), y: rowHeight * (CGFloat(slot / 7) + 0.5))
            path = path.union(.drop(at: center, radius: radius))
            if days.contains(day + 1), slot % 7 < 6 {
                let next = CGPoint(x: center.x + step, y: center.y)
                path = path.union(.neck(from: center, radius, to: next, radius, waist: 6))
            }
        }
        return path
    }
}

struct MeltWorkoutDetailScreen: View {
    let model: WorkoutDetailModel

    var body: some View {
        GeometryReader { proxy in
            let safeTop = proxy.safeAreaInsets.top
            let width = proxy.size.width - DesignSystem.Spacing.page * 2
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: max(0, 210 - safeTop))
                    MeltWordmark(text: model.name, width: width - 4, lineLimit: 2, maxFontSize: 104)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.date, format: .dateTime.weekday(.wide).month(.wide).day().year())
                        Text(model.summary)
                    }
                    .font(DesignSystem.Typography.sans(17, weight: .semibold))
                    .foregroundStyle(DesignSystem.Colors.ink)
                    .padding(.top, 16)
                    .padding(.leading, 4)

                    VStack(alignment: .leading, spacing: 26) {
                        ForEach(model.entries) { entry in
                            VStack(alignment: .leading, spacing: 10) {
                                Text(entry.name)
                                    .font(DesignSystem.Typography.sans(25, weight: .bold))
                                    .tracking(-1)
                                    .foregroundStyle(DesignSystem.Colors.ink)
                                    .padding(.leading, 4)
                                    .accessibilityAddTraits(.isHeader)
                                if entry.sets.isEmpty {
                                    Text("No sets done")
                                        .font(DesignSystem.Typography.body)
                                        .foregroundStyle(DesignSystem.Colors.ink3)
                                        .padding(.leading, 4)
                                } else {
                                    MeltSetChain(sets: entry.sets, width: width, ground: .accent)
                                }
                            }
                        }
                    }
                    .padding(.top, 34)
                    Color.clear.frame(height: DesignSystem.Spacing.tabBarClearance)
                }
                .padding(.horizontal, DesignSystem.Spacing.page)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(alignment: .top) {
                    photo.frame(height: 400).offset(y: -safeTop)
                }
            }
        }
        .background(MeltBackground())
    }

    private var photo: MeltPhoto {
        switch model.kind {
        case .strength: return MeltPhoto(name: "melt_strength", width: 430, x: -10, y: -160, fade: 180...370)
        case .cardio: return MeltPhoto(name: "melt_cardio", width: 430, x: -20, y: -172, fade: 180...370)
        case .mobility: return MeltPhoto(name: "melt_mobility", width: 430, x: -14, y: -130, fade: 180...370)
        }
    }
}
