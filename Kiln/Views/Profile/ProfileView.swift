import SwiftUI
import SwiftData

struct ProfileView: View {
    @Query(filter: #Predicate<Workout> { $0.isInProgress == false }) private var completedWorkouts: [Workout]

    @Environment(WorkoutSessionManager.self) private var sessionManager
    @Environment(AuthService.self) private var authService
    @Environment(WorkoutSyncService.self) private var syncService
    @Environment(AlertSoundService.self) private var alertSoundService

    @State private var showLogoutConfirmation = false

    // MARK: - Derived

    private var setCount: Int {
        completedWorkouts.reduce(0) { sum, workout in
            sum + workout.exercises.reduce(0) { $0 + $1.sets.filter(\.isCompleted).count }
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: DesignSystem.Spacing.lg) {
                ThemeStore.shared.theme.profileHeader(ProfileHeaderModel(
                    name: authService.userName ?? "User",
                    workoutCount: completedWorkouts.count,
                    setCount: setCount
                ))

                WorkoutsPerWeekChart(workouts: completedWorkouts)
                    .padding(.horizontal, DesignSystem.Spacing.page + 4)

                // Customizable per-exercise graphs
                ProfileChartsSection(workouts: completedWorkouts)

                // Alert sound picker
                alertSoundCard
                    .padding(.horizontal, DesignSystem.Spacing.page)

                // Sync status & log out
                syncAndLogoutCard
                    .padding(.horizontal, DesignSystem.Spacing.page)

                Color.clear.frame(height: DesignSystem.Spacing.tabBarClearance)
            }
        }
        .ignoresSafeArea(edges: .top)
        .screenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            syncService.totalCompletedCount = completedWorkouts.count
        }
        .alert("Log out of Kiln?", isPresented: $showLogoutConfirmation) {
            Button("Log Out", role: .destructive) {
                if sessionManager.activeWorkout != nil {
                    sessionManager.reset()
                }
                authService.logout()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if sessionManager.activeWorkout != nil {
                Text("Your active workout will be lost.")
            } else {
                Text("You'll need to enter your API key to log back in.")
            }
        }
    }

    // MARK: - Alert sound card

    private var alertSoundCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: DesignSystem.Spacing.sm) {
                Image(systemName: "speaker.wave.2")
                    .font(.system(size: 14))
                    .foregroundStyle(DesignSystem.Colors.ink3)
                Text("Rest Timer Sound")
                    .font(DesignSystem.Typography.sans(16, weight: .semibold))
                    .foregroundStyle(DesignSystem.Colors.ink)
                Spacer()
            }
            .padding(20)

            Divider().overlay(DesignSystem.Colors.surfaceStrong)

            ForEach(Array(AlertSound.allCases.enumerated()), id: \.element.id) { index, sound in
                Button {
                    alertSoundService.selected = sound
                    alertSoundService.preview(sound)
                } label: {
                    HStack(spacing: DesignSystem.Spacing.sm) {
                        let selected = alertSoundService.selected == sound
                        Circle()
                            .strokeBorder(
                                selected ? DesignSystem.Colors.accent : DesignSystem.Colors.ink3,
                                lineWidth: selected ? 5 : 1.5
                            )
                            .frame(width: 18, height: 18)
                        Text(sound.displayName)
                            .font(DesignSystem.Typography.sans(16, weight: .medium))
                            .foregroundStyle(DesignSystem.Colors.ink)
                        Spacer()
                        Image(systemName: "play.circle")
                            .font(.system(size: 16))
                            .foregroundStyle(DesignSystem.Colors.ink3)
                    }
                    .padding(.horizontal, DesignSystem.Spacing.page)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if index < AlertSound.allCases.count - 1 {
                    Divider().overlay(DesignSystem.Colors.surfaceStrong)
                        .padding(.leading, 20)
                }
            }
            .padding(.vertical, DesignSystem.Spacing.xs)
        }
        .card()
    }

    // MARK: - Sync + Logout

    private var syncAndLogoutCard: some View {
        VStack(spacing: 0) {
            // Sync status row
            HStack(spacing: DesignSystem.Spacing.sm) {
                if syncService.isSyncing {
                    ProgressView()
                        .tint(DesignSystem.Colors.ink3)
                    Text("Syncing workouts...")
                        .font(DesignSystem.Typography.sans(16, weight: .medium))
                        .foregroundStyle(DesignSystem.Colors.ink2)
                } else if syncService.pendingCount == 0 {
                    Image(systemName: "checkmark.icloud")
                        .font(.system(size: 16))
                        .foregroundStyle(DesignSystem.Colors.accent)
                    Text("All workouts backed up")
                        .font(DesignSystem.Typography.sans(16, weight: .medium))
                        .foregroundStyle(DesignSystem.Colors.ink2)
                } else {
                    Image(systemName: "icloud.and.arrow.up")
                        .font(.system(size: 16))
                        .foregroundStyle(DesignSystem.Colors.ink3)
                    Text("\(syncService.pendingCount) workout\(syncService.pendingCount == 1 ? "" : "s") pending sync")
                        .font(DesignSystem.Typography.sans(16, weight: .medium))
                        .foregroundStyle(DesignSystem.Colors.ink2)
                }
                Spacer()
            }
            .padding(20)

            Divider().overlay(DesignSystem.Colors.surfaceStrong)

            // Log out row
            Button {
                showLogoutConfirmation = true
            } label: {
                HStack(spacing: DesignSystem.Spacing.sm) {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                        .font(.system(size: 16))
                        .foregroundStyle(DesignSystem.Colors.danger)
                    Text("Log Out")
                        .font(DesignSystem.Typography.sans(16, weight: .semibold))
                        .foregroundStyle(DesignSystem.Colors.danger)
                    Spacer()
                }
                .padding(20)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .card()
    }
}
