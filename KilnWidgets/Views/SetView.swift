import SwiftUI
import WidgetKit
import AppIntents

struct SetView: View {
    let context: ActivityViewContext<WorkoutActivityAttributes>

    var body: some View {
        VStack(spacing: 12) {
            ActivityHeader(title: context.state.exerciseName) {
                Button(intent: CompleteSetIntent()) {
                    Text("Done").activityButton()
                }
                .buttonStyle(.plain)
            }
            SetSummariesRow(state: context.state)
            inputFieldsRow
        }
        .activityChrome()
    }

    @ViewBuilder
    private var inputFieldsRow: some View {
        let category = context.state.equipmentCategory
        HStack(spacing: 8) {
            if category == "weightReps" || category == "weightDistance" || category == "weightedBodyweight" {
                stepperBin(
                    label: "weight",
                    value: (context.state.weight ?? 0).formattedWeight,
                    unit: "lbs",
                    decrementIntent: AdjustWeightIntent(delta: -1),
                    incrementIntent: AdjustWeightIntent(delta: 1)
                )
            }

            if category == "weightReps" || category == "repsOnly" || category == "weightedBodyweight" {
                stepperBin(
                    label: "reps",
                    value: "\(context.state.reps ?? 0)",
                    unit: nil,
                    decrementIntent: AdjustRepsIntent(delta: -1),
                    incrementIntent: AdjustRepsIntent(delta: 1)
                )
            }

            if category == "duration" {
                stepperBin(
                    label: "seconds",
                    value: "\(Int(context.state.duration ?? 0))",
                    unit: "s",
                    decrementIntent: AdjustWeightIntent(delta: -5),
                    incrementIntent: AdjustWeightIntent(delta: 5)
                )
            }

            if category == "distance" || category == "weightDistance" {
                stepperBin(
                    label: "distance",
                    value: String(format: "%.1f", context.state.distance ?? 0),
                    unit: "mi",
                    decrementIntent: AdjustWeightIntent(delta: -0.1),
                    incrementIntent: AdjustWeightIntent(delta: 0.1)
                )
            }
        }
    }

    private func stepperBin<D: AppIntent, I: AppIntent>(
        label: String,
        value: String,
        unit: String?,
        decrementIntent: D,
        incrementIntent: I
    ) -> some View {
        HStack(spacing: 4) {
            stepperButton("minus", label: "Less \(label)", intent: decrementIntent)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(WidgetDesign.text(20, .bold))
                    .foregroundStyle(WidgetDesign.palette.ink)
                Text(unit ?? label)
                    .font(WidgetDesign.text(12, .semibold))
                    .foregroundStyle(WidgetDesign.palette.ink3)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity)
            stepperButton("plus", label: "More \(label)", intent: incrementIntent)
        }
        .padding(6)
        .background(WidgetDesign.palette.surface, in: .capsule)
    }

    private func stepperButton<I: AppIntent>(_ icon: String, label: String, intent: I) -> some View {
        Button(intent: intent) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(WidgetDesign.palette.ink)
                .frame(width: 34, height: 34)
                .background(WidgetDesign.palette.surfaceStrong, in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
