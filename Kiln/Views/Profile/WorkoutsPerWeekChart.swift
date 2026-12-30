import SwiftUI
import SwiftData

struct WorkoutsPerWeekChart: View {
    let workouts: [Workout]

    var body: some View {
        ThemeStore.shared.theme.weeklyChart(weeks)
    }

    private var weeks: [WeekCount] {
        let calendar = Calendar.current
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: .now)?.start else { return [] }
        let completions = workouts.compactMap(\.completedAt)
        return (0..<8).reversed().compactMap { weeksAgo in
            guard let start = calendar.date(byAdding: .weekOfYear, value: -weeksAgo, to: thisWeek),
                  let end = calendar.date(byAdding: .weekOfYear, value: 1, to: start) else { return nil }
            return WeekCount(
                id: start,
                label: start.formatted(.dateTime.month(.abbreviated).day()),
                count: completions.filter { $0 >= start && $0 < end }.count
            )
        }
    }
}
