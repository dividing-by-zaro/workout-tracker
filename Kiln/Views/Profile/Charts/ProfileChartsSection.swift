import SwiftUI
import SwiftData

struct ProfileChartsSection: View {
    let workouts: [Workout]

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ProfileChartConfig.sortOrder) private var configs: [ProfileChartConfig]

    @State private var editingConfig: ProfileChartConfig?
    @State private var showingCreate = false

    var body: some View {
        VStack(spacing: DesignSystem.Spacing.card) {
            sectionHeader
                .padding(.leading, DesignSystem.Spacing.page + 4)
                .padding(.trailing, DesignSystem.Spacing.page - 10)

            ForEach(configs) { config in
                CustomChartCard(
                    config: config,
                    workouts: workouts,
                    onEdit: { editingConfig = config },
                    onDelete: { delete(config) }
                )
                .padding(.horizontal, DesignSystem.Spacing.page)
            }
        }
        .sheet(isPresented: $showingCreate) {
            ChartConfigEditorView(mode: .create) { exerciseId, exerciseName, metric, range, customStart, customEnd in
                let config = ProfileChartConfig(
                    sortOrder: (configs.map(\.sortOrder).max() ?? -1) + 1,
                    exerciseId: exerciseId,
                    exerciseName: exerciseName,
                    metric: metric,
                    range: range,
                    customStart: customStart,
                    customEnd: customEnd
                )
                modelContext.insert(config)
                try? modelContext.save()
            }
        }
        .sheet(item: $editingConfig) { config in
            ChartConfigEditorView(mode: .edit(config)) { exerciseId, exerciseName, metric, range, customStart, customEnd in
                config.exerciseId = exerciseId
                config.exerciseName = exerciseName
                config.metric = metric
                config.range = range
                config.customStart = customStart
                config.customEnd = customEnd
                try? modelContext.save()
            }
        }
    }

    private var sectionHeader: some View {
        HStack(spacing: DesignSystem.Spacing.sm) {
            Text("Custom graphs")
                .font(DesignSystem.Typography.sans(20, weight: .semibold))
                .foregroundStyle(DesignSystem.Colors.ink)
            Spacer()
            Button {
                showingCreate = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(DesignSystem.Colors.ink)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("New graph")
        }
    }

    private func delete(_ config: ProfileChartConfig) {
        modelContext.delete(config)
        try? modelContext.save()
    }
}
