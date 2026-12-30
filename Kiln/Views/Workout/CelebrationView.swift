import SwiftUI

struct CelebrationView: View {
    let data: CelebrationData
    let onDismiss: () -> Void

    var body: some View {
        ThemeStore.shared.theme.finishScreen(FinishScreenModel(
            workoutCount: data.workoutCount,
            kind: data.kind,
            stats: stats,
            records: data.personalRecords,
            done: onDismiss
        ))
    }

    /// Only what this workout tracked.
    private var stats: [FinishScreenModel.Stat] {
        var stats = [FinishScreenModel.Stat(label: "Time", value: data.duration)]
        if data.hasWeightStats && data.totalVolume > 0 {
            stats.append(.init(label: "Lifted", value: "\(Int(data.totalVolume.rounded()).formatted()) lb"))
        }
        if data.hasDistanceStats && data.totalDistance > 0 {
            stats.append(.init(label: "Distance", value: String(format: "%.1f mi", data.totalDistance)))
        }
        if data.totalSets > 0 {
            stats.append(.init(label: "Sets", value: data.totalSets.formatted()))
        }
        if data.hasRepsStats && data.totalReps > 0 {
            stats.append(.init(label: "Reps", value: data.totalReps.formatted()))
        }
        return stats
    }
}
