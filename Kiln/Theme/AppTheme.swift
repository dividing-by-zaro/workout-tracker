import SwiftUI

/// A visual theme: tokens, plus the parts of the app whose shape, not just colour, belongs to
/// the theme.
///
/// Screens own the data and the logic. They hand each part a plain model and never check which
/// theme is active, so a theme can draw a part in any way it likes.
///
/// To add a theme:
/// 1. Add a case to `ThemeID` and its `ThemeTokens` (`Kiln/Shared/ThemeTokens.swift`).
/// 2. Conform a type to `AppTheme` in `Kiln/Theme/<Name>/`; the compiler lists what is missing.
/// 3. Return it from `ThemeID.theme` below. `ThemeTests` then covers it automatically.
protocol AppTheme {
    var tokens: ThemeTokens { get }
    var metrics: ThemeMetrics { get }
    var colorScheme: ColorScheme { get }

    /// Full-screen background of ordinary screens. Ignores the safe area.
    func background() -> AnyView
    func tabBar(_ model: TabBarModel) -> AnyView
    /// A name or title as display lettering, fitted to `width`.
    func wordmark(_ text: String, width: CGFloat, lineLimit: Int) -> AnyView
    /// The sets of one exercise in a row, wrapping when they don't fit `width`.
    func setChain(_ sets: [SetChip], width: CGFloat) -> AnyView
    func workoutsScreen(_ model: WorkoutsScreenModel) -> AnyView
    func setRowColors(_ state: SetRowState) -> SetRowColors
    /// Fills the gap between two neighbours in an exercise's stack of sets.
    func setConnector(above: SetStackItem, below: SetStackItem) -> AnyView
    func restTimer(_ model: RestTimerModel) -> AnyView
    func finishScreen(_ model: FinishScreenModel) -> AnyView
    func historyScreen(_ model: HistoryScreenModel) -> AnyView
    func workoutDetailScreen(_ model: WorkoutDetailModel) -> AnyView
    func exercisesScreen(_ model: ExercisesScreenModel) -> AnyView
    func exerciseScreen(_ model: ExerciseScreenModel) -> AnyView
    func profileScreen(_ model: ProfileScreenModel) -> AnyView
    /// Messages the user sent one after another.
    func chatBubbles(_ texts: [String]) -> AnyView
    func chatInput(_ model: ChatInputModel) -> AnyView
}

extension ThemeID {
    var theme: any AppTheme {
        switch self {
        case .melt: return MeltTheme()
        }
    }
}

struct ThemeMetrics {
    /// Corner radii.
    let card: CGFloat
    let row: CGFloat
    let control: CGFloat
    let button: CGFloat
}

/// The active theme. `DesignSystem` reads it, so views follow it without passing it around.
@Observable
final class ThemeStore {
    static let shared = ThemeStore()

    var id: ThemeID {
        didSet {
            ThemeID.stored = id
            theme = id.theme
        }
    }
    private(set) var theme: any AppTheme

    private init() {
        let stored = ThemeID.stored
        id = stored
        theme = stored.theme
    }
}

// MARK: - Models

struct TabBarModel {
    struct Item: Identifiable {
        let id: Int
        let icon: String
        let label: String
        let isSelected: Bool
        let action: () -> Void
    }

    let items: [Item]
    /// Whether the content behind the bar is accent-colored; see `tabBarOnAccent(_:)`.
    let isOnAccent: Bool
}

struct WorkoutsScreenModel {
    struct Template: Identifiable {
        let id: UUID
        let name: String
        let kind: WorkoutKind
        let exercises: [String]
        let averageDuration: String?
        let lastDone: String?
        let start: () -> Void
        let edit: () -> Void
        let delete: () -> Void

        /// "45 min, today"
        var summary: String {
            [averageDuration, lastDone].compactMap { $0 }.joined(separator: ", ")
        }
    }

    /// Most recently used first.
    let templates: [Template]
    let newTemplate: () -> Void
    let openChat: () -> Void
}

enum SetRowState {
    case done, current, upcoming
}

enum SetStackItem: Equatable {
    case set(SetRowState)
    case rest
}

struct SetRowColors {
    let fill: Color
    let ink: Color
    let ink2: Color
    /// The complete button: its outline, or its fill once the set is done.
    let check: Color
}

struct RestTimerModel {
    let remainingSeconds: Int
    /// 1 at the start of the rest, 0 at the end.
    let remainingFraction: Double
    let skip: () -> Void

    var time: String { String(format: "%d:%02d", remainingSeconds / 60, remainingSeconds % 60) }
}

struct FinishScreenModel {
    struct Stat: Identifiable {
        let label: String
        let value: String
        var id: String { label }
    }

    let workoutCount: Int
    let kind: WorkoutKind
    let stats: [Stat]
    let records: [PersonalRecord]
    let done: () -> Void
}

/// One set, written as "55 × 10", "3.1 mi" or "45 s".
struct SetChip {
    let value: String
    /// Reps of a weighted set.
    let reps: String?
    /// How heavy the set is compared to the heaviest one next to it, 0 to 1.
    let intensity: Double
    let rpe: Double?

    var label: String { [value, reps].compactMap { $0 }.joined(separator: " × ") }
}

struct HistoryScreenModel {
    struct Month: Identifiable {
        /// Start of the month.
        let id: Date
        let workouts: [Item]
    }

    struct Item: Identifiable {
        let id: UUID
        let name: String
        let date: Date
        /// Duration and volume or distance. A closure, because it reads every set.
        let stats: () -> [String]
        let open: () -> Void
        let edit: () -> Void
        let delete: () -> Void
    }

    /// Newest first.
    let months: [Month]
}

struct WorkoutDetailModel {
    struct Entry: Identifiable {
        let id: UUID
        let name: String
        let sets: [SetChip]
    }

    let name: String
    let kind: WorkoutKind
    let date: Date
    let summary: String
    let entries: [Entry]
}

struct ExercisesScreenModel {
    struct Item: Identifiable {
        let id: UUID
        let name: String
        /// How many workouts it was logged in.
        let count: Int
        let best: String?
        /// Only set when another exercise has the same name.
        let equipment: String?
        let open: () -> Void
    }

    let items: [Item]
    /// The highest count of all exercises, also those a search hides.
    let highestCount: Int
    let search: Binding<String>
}

struct ExerciseScreenModel {
    struct Session: Identifiable {
        let id: UUID
        let date: Date
        let sets: [SetChip]
    }

    let name: String
    let summary: String
    let note: String?
    let editNote: () -> Void
    /// What `points` shows, such as "Heaviest set".
    let progressTitle: String
    /// Oldest first.
    let points: [ChartPoint]
    let formatValue: (Double) -> String
    /// Newest first.
    let sessions: [Session]
}

struct ProfileScreenModel {
    struct Graph: Identifiable {
        struct Range: Identifiable {
            let id: String
            let isSelected: Bool
            let select: () -> Void
        }

        let id: UUID
        let exerciseName: String
        let metric: String
        let unit: String
        /// Oldest first.
        let points: [ChartPoint]
        let ranges: [Range]
        let edit: () -> Void
        let delete: () -> Void
    }

    struct Sound: Identifiable {
        let id: String
        let name: String
        let isSelected: Bool
        let select: () -> Void
    }

    let name: String
    let workoutCount: Int
    let setCount: Int
    let weeks: [WeekCount]
    let graphs: [Graph]
    let newGraph: () -> Void
    let sounds: [Sound]
    let syncStatus: String
    let logOut: () -> Void
}

struct WeekCount: Identifiable {
    let id: Date
    let label: String
    let count: Int
}

struct ChatInputModel {
    let text: Binding<String>
    let focus: FocusState<Bool>.Binding
    let prompt: String
    /// The input steps back while something waits to be applied.
    let isSecondary: Bool
    let canSend: Bool
    let send: () -> Void
}

// MARK: - Tab bar backdrop

/// Lets the screen in front tell the tab bar that it has accent-colored content behind it.
@MainActor
@Observable
final class TabBarBackdrop {
    private(set) var isAccent = false
    @ObservationIgnored private var owner: UUID?

    func set(_ isAccent: Bool, owner: UUID) {
        self.owner = owner
        if self.isAccent != isAccent { self.isAccent = isAccent }
    }

    func clear(owner: UUID) {
        if self.owner == owner { isAccent = false }
    }
}

extension View {
    func tabBarOnAccent(_ isOnAccent: Bool) -> some View {
        modifier(TabBarOnAccent(isOnAccent: isOnAccent))
    }
}

private struct TabBarOnAccent: ViewModifier {
    let isOnAccent: Bool
    @Environment(TabBarBackdrop.self) private var backdrop: TabBarBackdrop?
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { backdrop?.set(isOnAccent, owner: id) }
            .onChange(of: isOnAccent) { backdrop?.set(isOnAccent, owner: id) }
            .onDisappear { backdrop?.clear(owner: id) }
    }
}
