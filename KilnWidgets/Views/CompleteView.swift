import SwiftUI
import WidgetKit

struct CompleteView: View {
    let context: ActivityViewContext<WorkoutActivityAttributes>

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "checkmark")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(WidgetDesign.palette.onAccent)
                .frame(width: 48, height: 48)
                .background(WidgetDesign.palette.accent, in: .circle)

            VStack(alignment: .leading, spacing: 2) {
                Text("All sets done")
                    .font(WidgetDesign.display(24))
                    .tracking(-0.9)
                    .foregroundStyle(WidgetDesign.palette.ink)
                HStack(spacing: 6) {
                    Text(context.attributes.workoutName).lineLimit(1)
                    Text(context.attributes.workoutStartedAt, style: .timer)
                }
                .font(WidgetDesign.text(14, .semibold))
                .foregroundStyle(WidgetDesign.palette.ink2)
                Text("Tap to open the app and finish")
                    .font(WidgetDesign.text(13))
                    .foregroundStyle(WidgetDesign.palette.ink3)
            }
            Spacer(minLength: 0)
        }
        .activityChrome()
    }
}
