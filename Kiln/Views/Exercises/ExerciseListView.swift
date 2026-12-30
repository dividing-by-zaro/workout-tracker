import SwiftUI
import SwiftData

struct ExerciseListView: View {
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @State private var searchText = ""

    private var filteredExercises: [Exercise] {
        if searchText.isEmpty { return exercises }
        return exercises.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ScreenTitle("Exercises")

                searchField
                    .padding(.bottom, 12)

                content

                Color.clear.frame(height: DesignSystem.Spacing.tabBarClearance)
            }
        }
        .screenBackground()
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
    }

    // MARK: - Search field

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(DesignSystem.Colors.ink3)
            TextField("Search exercises", text: $searchText, prompt: Text("Search exercises").foregroundStyle(DesignSystem.Colors.ink3))
                .font(DesignSystem.Typography.sans(16, weight: .medium))
                .foregroundStyle(DesignSystem.Colors.ink)
                .textFieldStyle(.plain)
                .autocorrectionDisabled(true)
                .textInputAutocapitalization(.never)
        }
        .padding(.horizontal, 20)
        .frame(height: 50)
        .card(cornerRadius: DesignSystem.CornerRadius.button)
        .padding(.horizontal, DesignSystem.Spacing.page)
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if exercises.isEmpty {
            emptyState
        } else if filteredExercises.isEmpty {
            searchEmptyState
        } else {
            list
        }
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Text("No exercises yet.")
                .font(DesignSystem.Typography.body)
                .foregroundStyle(DesignSystem.Colors.ink3)
            Text("Exercises will appear here once you complete a workout.")
                .font(DesignSystem.Typography.caption)
                .foregroundStyle(DesignSystem.Colors.ink3)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 48)
        .padding(.horizontal, 24)
    }

    private var searchEmptyState: some View {
        VStack(spacing: 6) {
            Text("No exercises match \u{201C}\(searchText)\u{201D}.")
                .font(DesignSystem.Typography.body)
                .foregroundStyle(DesignSystem.Colors.ink3)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 48)
        .padding(.horizontal, 24)
    }

    private var list: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(filteredExercises.enumerated()), id: \.element.id) { index, exercise in
                NavigationLink {
                    ExerciseHistoryView(exercise: exercise)
                } label: {
                    row(for: exercise)
                }
                .buttonStyle(.plain)

                if index < filteredExercises.count - 1 {
                    Rectangle()
                        .fill(DesignSystem.Colors.hairline)
                        .frame(height: 1)
                        .padding(.horizontal, DesignSystem.Spacing.page + 4)
                }
            }
        }
    }

    private func row(for exercise: Exercise) -> some View {
        HStack(spacing: 8) {
            Text(exercise.name)
                .font(DesignSystem.Typography.sans(18, weight: .semibold))
                .foregroundStyle(DesignSystem.Colors.ink)
            Spacer()
            Text(exercise.resolvedEquipmentType.displayName)
                .font(DesignSystem.Typography.caption)
                .foregroundStyle(DesignSystem.Colors.ink3)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(DesignSystem.Colors.ink3)
        }
        .padding(.horizontal, DesignSystem.Spacing.page + 4)
        .padding(.vertical, 16)
        .contentShape(Rectangle())
    }
}
