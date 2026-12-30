import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(WorkoutSessionManager.self) private var sessionManager
    @Environment(WorkoutSyncService.self) private var syncService
    @Environment(WorkoutChatService.self) private var chat
    @Environment(\.modelContext) private var modelContext
    @State private var selectedTab = 0
    @State private var tabBarBackdrop = TabBarBackdrop()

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
            .environment(tabBarBackdrop)

            ThemeStore.shared.theme.tabBar(TabBarModel(items: tabItems, isOnAccent: tabBarBackdrop.isAccent))
        }
        .tint(DesignSystem.Colors.accent)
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

    private var tabItems: [TabBarModel.Item] {
        func tab(_ id: Int, _ icon: String, _ label: String) -> TabBarModel.Item {
            .init(id: id, icon: icon, label: label, isSelected: selectedTab == id) { selectedTab = id }
        }
        return [
            tab(0, "dumbbell", "Workouts"),
            tab(1, "clock", "History"),
            tab(2, "list.bullet", "Exercises"),
            tab(3, "person", "Profile"),
            // Opens over whichever tab is showing, so it never becomes the selection.
            .init(id: 4, icon: "text.bubble", label: "Chat", isSelected: false) { chat.isPresented = true }
        ]
    }
}
