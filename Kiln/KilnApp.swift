import SwiftUI
import SwiftData

@main
struct KilnApp: App {
    @State private var sessionManager = WorkoutSessionManager()
    @State private var authService = AuthService()
    @State private var syncService = WorkoutSyncService()
    @State private var alertSoundService = AlertSoundService()
    @State private var chatService = WorkoutChatService()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                if authService.isAuthenticated {
                    ContentView()
                        .environment(sessionManager)
                        .onAppear {
                            sessionManager.notificationService.requestPermission()
                            sessionManager.syncService = syncService
                        }
                        .onOpenURL { url in
                            sessionManager.shouldSwitchToWorkoutTab = true
                        }
                } else if authService.state == .checking {
                    // Brief loading state while checking Keychain
                    Color.clear
                        .screenBackground()
                } else {
                    LoginView()
                }
            }
            .environment(authService)
            .environment(syncService)
            .environment(alertSoundService)
            .environment(chatService)
            .preferredColorScheme(ThemeStore.shared.theme.colorScheme)
            .onAppear {
                authService.checkStoredAuth()
            }
            .onChange(of: authService.isAuthenticated) {
                if !authService.isAuthenticated { chatService.reset() }
            }
        }
        .modelContainer(for: [
            Exercise.self,
            WorkoutTemplate.self,
            TemplateExercise.self,
            Workout.self,
            WorkoutExercise.self,
            WorkoutSet.self,
            ProfileChartConfig.self
        ], isAutosaveEnabled: false)
        .onChange(of: scenePhase) {
            if scenePhase == .active {
                if authService.isAuthenticated {
                    sessionManager.handleForegroundResume()
                }
            }
        }
    }
}
