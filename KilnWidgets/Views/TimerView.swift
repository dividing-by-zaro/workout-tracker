import SwiftUI
import WidgetKit
import AppIntents

struct TimerView: View {
    let context: ActivityViewContext<WorkoutActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ActivityHeader(title: context.state.exerciseName) {
                Button(intent: SkipRestIntent()) {
                    Text("Skip").activityButton()
                }
                .buttonStyle(.plain)
            }

            SetSummariesRow(state: context.state)

            Text(timerInterval: timerStart...context.state.restTimerEndDate, countsDown: true)
                .font(WidgetDesign.numeral(40))
                .foregroundStyle(WidgetDesign.palette.ink)
                .frame(maxWidth: .infinity, alignment: .leading)

            // The only kind of bar that keeps moving without the app running.
            ProgressView(
                timerInterval: timerStart...context.state.restTimerEndDate,
                countsDown: false,
                label: { EmptyView() },
                currentValueLabel: { EmptyView() }
            )
            .tint(WidgetDesign.palette.accent)
        }
        .activityChrome()
    }

    private var timerStart: Date {
        context.state.restTimerEndDate.addingTimeInterval(-Double(context.state.restTotalSeconds))
    }
}
