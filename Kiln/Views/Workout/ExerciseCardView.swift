import SwiftUI
import SwiftData

struct ExerciseCardView: View {
    @Bindable var workoutExercise: WorkoutExercise
    @Environment(\.modelContext) private var modelContext
    let preFillData: [PreFillData]
    var restTimer: RestTimerService? = nil
    var lastCompletedSetId: UUID? = nil
    /// The next set to do in the whole workout.
    var currentSetId: UUID? = nil
    var onCompleteSet: (WorkoutSet) -> Void
    var onDeleteSet: ((WorkoutSet) -> Void)?
    var onSwapExercise: (() -> Void)?
    var onRemoveExercise: (() -> Void)?
    var onSkipRest: (() -> Void)? = nil

    private var equipmentType: EquipmentType {
        workoutExercise.exercise?.resolvedEquipmentType ?? .barbell
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerRow

            if let exercise = workoutExercise.exercise {
                note(for: exercise)
                    .padding(.top, 4)
                    .padding(.horizontal, 4)
            }

            columnTitles
                .padding(.top, 14)
                .padding(.bottom, 8)

            setsStack

            Button("Add set", action: addSet)
                .buttonStyle(.plain)
                .font(DesignSystem.Typography.button)
                .foregroundStyle(DesignSystem.Colors.ink)
                .padding(.horizontal, 4)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.78), value: restTimer?.isRunning)
        .animation(.spring(response: 0.4, dampingFraction: 0.78), value: lastCompletedSetId)
    }

    // MARK: - Header

    private var headerRow: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Text(workoutExercise.exercise?.name ?? "Exercise")
                .font(DesignSystem.Typography.exerciseTitle)
                .tracking(-1.8)
                .foregroundStyle(DesignSystem.Colors.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 4)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 0)

            Menu {
                Button { onSwapExercise?() } label: {
                    Label("Swap Exercise", systemImage: "arrow.triangle.2.circlepath")
                }
                Button(role: .destructive) { onRemoveExercise?() } label: {
                    Label("Remove Exercise", systemImage: DesignSystem.Icon.delete)
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(DesignSystem.Colors.ink)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Exercise options")
        }
    }

    private func note(for exercise: Exercise) -> some View {
        @Bindable var exercise = exercise
        return NotesSection(
            title: "Exercise Note",
            placeholder: "Add a note",
            notes: $exercise.notes,
            onSave: {
                try? modelContext.save()
                WorkoutSessionManager.shared?.syncService?.syncExerciseMetadataChange(
                    for: exercise, in: modelContext
                )
            }
        )
    }

    /// Equipment and rest time, then a title above each value in the rows.
    private var columnTitles: some View {
        HStack(spacing: SetRowLayout.spacing) {
            Text(equipmentLabel)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(Array(SetField.fields(for: equipmentType).enumerated()), id: \.element) { index, field in
                if index > 0 { Color.clear.frame(width: SetRowLayout.separator, height: 1) }
                Text(field.title(for: equipmentType)).frame(width: field.width)
            }
            Color.clear.frame(width: SetRowLayout.check + 6, height: 1)
        }
        .font(DesignSystem.Typography.sans(15, weight: .semibold))
        .foregroundStyle(DesignSystem.Colors.ink3)
        .padding(.leading, 4)
        .padding(.trailing, SetRowLayout.trailing)
        .accessibilityHidden(true)
    }

    private var equipmentLabel: String {
        let name = equipmentType.displayName
        guard let rest = workoutExercise.exercise?.defaultRestSeconds else { return name }
        return "\(name), \(rest) s rest"
    }

    // MARK: - Sets stack

    private func state(of set: WorkoutSet) -> SetRowState {
        if set.isCompleted { return .done }
        return set.id == currentSetId ? .current : .upcoming
    }

    private var setsStack: some View {
        let sets = workoutExercise.sortedSets
        let theme = ThemeStore.shared.theme

        return VStack(spacing: 0) {
            ForEach(Array(sets.enumerated()), id: \.element.id) { index, workoutSet in
                let isResting = restTimer?.isRunning == true && workoutSet.id == lastCompletedSetId

                SwipeToDelete {
                    removeSet(workoutSet)
                } content: {
                    SetRowView(
                        workoutSet: workoutSet,
                        equipmentType: equipmentType,
                        previousData: index < preFillData.count ? preFillData[index] : nil,
                        state: state(of: workoutSet),
                        setNumber: index + 1,
                        onComplete: { onCompleteSet(workoutSet) }
                    )
                }

                if isResting, let restTimer {
                    VStack(spacing: 0) {
                        theme.setConnector(above: .set(.done), below: .rest)
                        RestTimerView(restTimer: restTimer, onSkip: onSkipRest)
                    }
                    .transition(.scale(scale: 0.6, anchor: .top).combined(with: .opacity))
                }

                if index + 1 < sets.count {
                    theme.setConnector(
                        above: isResting ? .rest : .set(state(of: workoutSet)),
                        below: .set(state(of: sets[index + 1]))
                    )
                }
            }
        }
    }

    private func addSet() {
        let existingSets = workoutExercise.sortedSets
        let newOrder = existingSets.count
        let lastSet = existingSets.last

        let newSet = WorkoutSet(
            order: newOrder,
            weight: lastSet?.weight,
            reps: lastSet?.reps,
            distance: lastSet?.distance,
            seconds: lastSet?.seconds,
            workoutExercise: workoutExercise
        )
        modelContext.insert(newSet)
        try? modelContext.save()
    }

    private func removeSet(_ workoutSet: WorkoutSet) {
        if let onDeleteSet {
            onDeleteSet(workoutSet)
        } else {
            modelContext.delete(workoutSet)
            try? modelContext.save()
        }
    }
}
