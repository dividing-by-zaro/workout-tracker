import SwiftUI
import SwiftData

struct ActiveWorkoutView: View {
    @Environment(WorkoutSessionManager.self) private var sessionManager
    @Environment(\.modelContext) private var modelContext
    @State private var showEndConfirmation = false
    @State private var showExercisePicker = false
    @State private var swappingExercise: WorkoutExercise?
    @State private var showReorderSheet = false
    @State private var templateDiff: TemplateDiff?
    @State private var preFillCache: [UUID: [PreFillData]] = [:]

    var body: some View {
        if let workout = sessionManager.activeWorkout {
            let currentSetId = workout.sortedExercises.lazy.flatMap(\.sortedSets).first { !$0.isCompleted }?.id
            VStack(spacing: 0) {
                header(workout: workout)

                ScrollView {
                    VStack(spacing: DesignSystem.Spacing.lg) {
                        workoutNote(workout)

                        ForEach(workout.sortedExercises) { workoutExercise in
                            let preFill = preFillCache[workoutExercise.id] ?? []
                            ExerciseCardView(
                                workoutExercise: workoutExercise,
                                preFillData: preFill,
                                restTimer: sessionManager.restTimer,
                                lastCompletedSetId: sessionManager.lastCompletedSetId,
                                currentSetId: currentSetId,
                                onCompleteSet: { workoutSet in
                                    sessionManager.completeSet(workoutSet, context: modelContext)
                                },
                                onDeleteSet: { workoutSet in
                                    sessionManager.deleteSet(workoutSet, context: modelContext)
                                },
                                onSwapExercise: {
                                    swappingExercise = workoutExercise
                                },
                                onRemoveExercise: {
                                    removeExercise(workoutExercise)
                                },
                                onSkipRest: {
                                    sessionManager.skipRestTimer()
                                }
                            )
                            .padding(.horizontal, DesignSystem.Spacing.page)
                        }

                        WorkoutChatButton(title: "Tell Kiln what to change")
                            .padding(.horizontal, DesignSystem.Spacing.page)

                        Color.clear
                            .frame(height: DesignSystem.Spacing.tabBarClearance)
                    }
                    .padding(.vertical, DesignSystem.Spacing.sm)
                }
            }
            .screenBackground()
            .sheet(isPresented: $showExercisePicker) {
                ExercisePickerView { exercise in
                    addExercise(exercise, to: workout)
                }
            }
            .sheet(item: $swappingExercise) { workoutExercise in
                ExercisePickerView { newExercise in
                    swapExercise(workoutExercise, with: newExercise)
                }
            }
            .sheet(isPresented: $showReorderSheet) {
                ExerciseReorderView(workout: workout)
            }
            .overlay {
                if showEndConfirmation {
                    endWorkoutOverlay
                }
            }
            .overlay(alignment: .top) {
                if sessionManager.showResumedToast {
                    Text("Workout resumed")
                        .font(DesignSystem.Typography.caption)
                        .foregroundStyle(DesignSystem.Colors.ink2)
                        .padding(.horizontal, DesignSystem.Spacing.md)
                        .padding(.vertical, DesignSystem.Spacing.sm)
                        .background(DesignSystem.Colors.surface)
                        .overlay(
                            Capsule().stroke(DesignSystem.Colors.hairline, lineWidth: 1)
                        )
                        .clipShape(Capsule())
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .onAppear {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                withAnimation { sessionManager.showResumedToast = false }
                            }
                        }
                }
            }
            .animation(.easeInOut(duration: 0.3), value: sessionManager.showResumedToast)
            .onAppear {
                refreshPreFillCache()
            }
            .onChange(of: workout.exercises.count) { refreshPreFillCache() }
        }
    }

    // MARK: - Header

    private func header(workout: Workout) -> some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 0) {
                Text(workout.name)
                    .foregroundStyle(DesignSystem.Colors.ink)
                    .lineLimit(1)
                Text(sessionManager.formattedElapsedTime)
                    .monospacedDigit()
                    .foregroundStyle(DesignSystem.Colors.ink3)
                    .accessibilityLabel("Elapsed time \(sessionManager.formattedElapsedTime)")
            }
            .font(DesignSystem.Typography.sans(20, weight: .semibold))

            Spacer(minLength: 8)

            iconButton("plus", label: "Add exercise") { showExercisePicker = true }
            iconButton("arrow.up.arrow.down", label: "Reorder exercises") { showReorderSheet = true }

            Button {
                templateDiff = sessionManager.computeTemplateDiff(context: modelContext)
                showEndConfirmation = true
            } label: {
                Text("End")
                    .font(DesignSystem.Typography.sans(17, weight: .bold))
                    .foregroundStyle(DesignSystem.Colors.onAccent)
                    .padding(.horizontal, 20)
                    .frame(height: 44)
                    .background(DesignSystem.Colors.accent, in: .rect(cornerRadius: DesignSystem.CornerRadius.button))
            }
            .buttonStyle(.plain)
            .padding(.leading, 4)
        }
        .padding(.leading, DesignSystem.Spacing.page + 4)
        .padding(.trailing, DesignSystem.Spacing.page)
        .padding(.vertical, 10)
    }

    private func iconButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(DesignSystem.Colors.ink)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func workoutNote(_ workout: Workout) -> some View {
        @Bindable var workout = workout
        return NotesSection(
            title: "Workout Note",
            placeholder: "A note for this workout",
            notes: $workout.notes,
            onSave: { try? modelContext.save() }
        )
        .padding(.horizontal, DesignSystem.Spacing.page + 4)
    }

    // MARK: - End Workout overlay

    private var endWorkoutOverlay: some View {
        let diff = templateDiff

        return ZStack {
            Color.black.opacity(0.6)
                .ignoresSafeArea()
                .onTapGesture { showEndConfirmation = false }

            VStack(spacing: DesignSystem.Spacing.card) {
                Text("End workout?")
                    .font(DesignSystem.Typography.display(30))
                    .tracking(-1.2)
                    .foregroundStyle(DesignSystem.Colors.ink)
                    .padding(.bottom, 4)

                Button("Finish") {
                    showEndConfirmation = false
                    sessionManager.finishWorkout(context: modelContext)
                }
                .buttonStyle(.primary)

                if let diff, diff.hasChanges {
                    Button {
                        showEndConfirmation = false
                        sessionManager.finishAndUpdateTemplate(context: modelContext)
                    } label: {
                        VStack(spacing: 2) {
                            Text("Finish & Update Template")
                                .font(DesignSystem.Typography.sans(18, weight: .bold))
                            Text(diff.description)
                                .font(DesignSystem.Typography.caption)
                        }
                    }
                    .buttonStyle(.primary)
                }

                Button {
                    showEndConfirmation = false
                    sessionManager.discardWorkout(context: modelContext)
                } label: {
                    Text("Discard")
                        .font(DesignSystem.Typography.button)
                        .foregroundStyle(DesignSystem.Colors.danger)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(DesignSystem.Colors.background, in: .rect(cornerRadius: DesignSystem.CornerRadius.button))
                }

                Button {
                    showEndConfirmation = false
                } label: {
                    Text("Cancel")
                        .font(DesignSystem.Typography.button)
                        .foregroundStyle(DesignSystem.Colors.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .padding(DesignSystem.Spacing.lg)
            .card()
            .padding(.horizontal, DesignSystem.Spacing.xl)
        }
    }

    // MARK: - Helpers

    private func addExercise(_ exercise: Exercise, to workout: Workout) {
        PreFillService.insertPrefilledExercise(exercise, into: workout, in: modelContext)
        try? modelContext.save()
        sessionManager.syncLiveActivityState()
        refreshPreFillCache()
    }

    private func swapExercise(_ workoutExercise: WorkoutExercise, with newExercise: Exercise) {
        PreFillService.replacePrefilledExercise(workoutExercise, with: newExercise, in: modelContext)
        try? modelContext.save()
        sessionManager.syncLiveActivityState()
        refreshPreFillCache()
    }

    private func removeExercise(_ workoutExercise: WorkoutExercise) {
        sessionManager.removeExercise(workoutExercise, context: modelContext)
    }

    private func refreshPreFillCache() {
        guard let workout = sessionManager.activeWorkout else { return }
        let completedWorkouts = WorkoutHistoryService.fetchCompletedWorkouts(context: modelContext) ?? []
        var cache: [UUID: [PreFillData]] = [:]
        for ex in workout.sortedExercises {
            guard let exercise = ex.exercise else { continue }
            cache[ex.id] = PreFillService.preFillSets(
                for: exercise,
                setCount: ex.sets.count,
                in: completedWorkouts
            )
        }
        preFillCache = cache
    }
}
