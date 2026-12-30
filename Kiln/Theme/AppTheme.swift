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
    func wordmark(_ text: String, width: CGFloat) -> AnyView
    func workoutsScreen(_ model: WorkoutsScreenModel) -> AnyView
    func setRowColors(_ state: SetRowState) -> SetRowColors
    /// Fills the gap between two neighbours in an exercise's stack of sets.
    func setConnector(above: SetStackItem, below: SetStackItem) -> AnyView
    func restTimer(_ model: RestTimerModel) -> AnyView
    func finishScreen(_ model: FinishScreenModel) -> AnyView
    func profileHeader(_ model: ProfileHeaderModel) -> AnyView
    func weeklyChart(_ weeks: [WeekCount]) -> AnyView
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
}

struct WorkoutsScreenModel {
    struct Template: Identifiable {
        let id: UUID
        let name: String
        let kind: WorkoutKind
        let exerciseCount: Int
        let averageDuration: String?
        let lastDone: String?
        let start: () -> Void
        let showDetails: () -> Void
        let edit: () -> Void
        let delete: () -> Void

        /// "3 exercises, 45 min, today"
        var summary: String {
            [exerciseCountLabel, averageDuration, lastDone].compactMap { $0 }.joined(separator: ", ")
        }

        var exerciseCountLabel: String {
            "\(exerciseCount) exercise\(exerciseCount == 1 ? "" : "s")"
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

struct ProfileHeaderModel {
    let name: String
    let workoutCount: Int
    let setCount: Int
}

struct WeekCount: Identifiable {
    let id: Date
    let label: String
    let count: Int
}
