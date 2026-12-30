import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(WorkoutSessionManager.self) private var sessionManager
    @Environment(WorkoutSyncService.self) private var syncService
    @Environment(WorkoutChatService.self) private var chat
    @Environment(\.modelContext) private var modelContext
    @State private var selectedTab = 0

    private let tabs: [KilnTabBar.TabConfig] = [
        .init(icon: "dumbbell", label: "Workouts", tag: 0),
        .init(icon: "clock", label: "History", tag: 1),
        .init(icon: "list.bullet", label: "Exercises", tag: 2),
        .init(icon: "person", label: "Profile", tag: 3)
    ]

    var body: some View {
        @Bindable var chat = chat
        ZStack(alignment: .bottom) {
            Group {
                switch selectedTab {
                case 0:
                    if sessionManager.isWorkoutInProgress {
                        ActiveWorkoutView()
                    } else {
                        StartWorkoutView()
                    }
                case 1:
                    NavigationStack {
                        HistoryListView()
                    }
                case 2:
                    NavigationStack {
                        ExerciseListView()
                    }
                case 3:
                    NavigationStack {
                        ProfileView()
                    }
                default:
                    EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            KilnTabBar(selection: $selectedTab, tabs: tabs, onChat: { chat.isPresented = true })
        }
        .tint(DesignSystem.Colors.brick2)
        .fullScreenCover(isPresented: Binding(
            get: { sessionManager.celebrationData != nil },
            set: { if !$0 { sessionManager.celebrationData = nil } }
        )) {
            if let data = sessionManager.celebrationData {
                CelebrationView(data: data, onDismiss: {
                    sessionManager.celebrationData = nil
                })
            } else {
                Color.clear.onAppear { sessionManager.celebrationData = nil }
            }
        }
        .sheet(isPresented: $chat.isPresented, onDismiss: {
            // The chat opens from any tab; take the user to the workout it changed.
            if chat.didDismiss(), sessionManager.isWorkoutInProgress { selectedTab = 0 }
        }) {
            WorkoutChatView()
        }
        .onAppear {
            sessionManager.checkForInterruptedWorkout(context: modelContext)
        }
        .task {
            await syncService.syncAllPending(context: modelContext)
        }
        .onChange(of: sessionManager.shouldSwitchToWorkoutTab) {
            if sessionManager.shouldSwitchToWorkoutTab {
                selectedTab = 0
                sessionManager.shouldSwitchToWorkoutTab = false
            }
        }
    }
}

// MARK: - KilnTabBar

private struct KilnTabBar: View {
    struct TabConfig: Identifiable {
        let icon: String
        let label: String
        let tag: Int
        var id: Int { tag }
    }

    @Binding var selection: Int
    let tabs: [TabConfig]
    let onChat: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(tabs) { tab in
                Button {
                    selection = tab.tag
                } label: {
                    label(icon: tab.icon, text: tab.label, isSelected: selection == tab.tag)
                }
                .buttonStyle(.plain)
            }
            // Opens over whichever tab is showing, so it never becomes the selection.
            Button(action: onChat) {
                label(icon: "text.bubble", text: "Chat", isSelected: false)
            }
            .buttonStyle(.plain)
        }
        .padding(6)
        .background(.ultraThinMaterial)
        .background(DesignSystem.Colors.card.opacity(0.94))
        .overlay {
            RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.tabBar)
                .strokeBorder(DesignSystem.Colors.cardEdge, lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.tabBar))
        .elevatedShadow()
        .padding(.horizontal, 14)
        .padding(.bottom, 18)
    }
    private func label(icon: String, text: String, isSelected: Bool) -> some View {
        let color = isSelected ? DesignSystem.Colors.brick2 : DesignSystem.Colors.ink3
        return VStack(spacing: 2) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .regular))
            Text(text)
                .font(DesignSystem.Typography.sans(10, weight: .semibold))
        }
        .foregroundStyle(color)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 10)
                    .fill(DesignSystem.Colors.tabActiveBg)
            }
        }
        .contentShape(Rectangle())
    }
}
