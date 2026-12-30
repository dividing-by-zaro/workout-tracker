import SwiftUI
import SwiftData

struct StartWorkoutView: View {
    @Environment(WorkoutSessionManager.self) private var sessionManager
    @Environment(WorkoutChatService.self) private var chat
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \WorkoutTemplate.lastUsedAt, order: .reverse) private var templates: [WorkoutTemplate]
    @Query(filter: #Predicate<Workout> { !$0.isInProgress }) private var completedWorkouts: [Workout]
    @State private var showTemplateEditor = false
    @State private var editingTemplate: WorkoutTemplate?
    @State private var detailTemplate: WorkoutTemplate?

    var body: some View {
        ThemeStore.shared.theme.workoutsScreen(WorkoutsScreenModel(
            templates: templates.map(model),
            newTemplate: { showTemplateEditor = true },
            openChat: { chat.isPresented = true }
        ))
        .sheet(isPresented: $showTemplateEditor) {
            TemplateEditorView()
        }
        .sheet(item: $editingTemplate) { template in
            TemplateEditorView(existingTemplate: template)
        }
        .sheet(item: $detailTemplate) { template in
            TemplateDetailSheet(
                template: template,
                summary: model(template).summary,
                timesCompleted: WorkoutHistoryService.templateSummary(for: template.name, in: completedWorkouts).workoutCount,
                onStart: { start(template) }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    private func model(_ template: WorkoutTemplate) -> WorkoutsScreenModel.Template {
        let lastCompletedAt = completedWorkouts
            .filter { $0.templateId == template.id }
            .compactMap(\.completedAt)
            .max()
        return WorkoutsScreenModel.Template(
            id: template.id,
            name: template.name,
            kind: WorkoutKind(exercises: template.exercises.compactMap(\.exercise)),
            exerciseCount: template.exercises.count,
            averageDuration: WorkoutHistoryService.templateSummary(for: template.name, in: completedWorkouts).averageDuration,
            lastDone: lastCompletedAt.map(relativeUsageLabel),
            start: { start(template) },
            showDetails: { detailTemplate = template },
            edit: { editingTemplate = template },
            delete: {
                modelContext.delete(template)
                try? modelContext.save()
            }
        )
    }

    private func start(_ template: WorkoutTemplate) {
        sessionManager.startWorkout(from: template, context: modelContext)
    }
}

private func relativeUsageLabel(_ date: Date) -> String {
    let calendar = Calendar.current
    let startOfToday = calendar.startOfDay(for: .now)
    let startOfDate = calendar.startOfDay(for: date)
    let days = calendar.dateComponents([.day], from: startOfDate, to: startOfToday).day ?? 0
    if days == 0 { return "today" }
    if days == 1 { return "yesterday" }
    if days < 30 { return "\(days) days ago" }
    let months = days / 30
    return months == 1 ? "1 month ago" : "\(months) months ago"
}
