import SwiftUI

/// Charcoal, bone and film grain. Lettering, finished sets and chart marks melt together.
struct MeltTheme: AppTheme {
    let tokens = ThemeTokens.melt
    let metrics = ThemeMetrics(card: 28, row: 32, control: 18, button: 32)
    let colorScheme = ColorScheme.dark

    func background() -> AnyView { AnyView(MeltBackground()) }
    func tabBar(_ model: TabBarModel) -> AnyView { AnyView(MeltTabBar(model: model)) }
    func wordmark(_ text: String, width: CGFloat, lineLimit: Int) -> AnyView {
        AnyView(MeltWordmark(text: text, width: width, lineLimit: lineLimit))
    }
    func setChain(_ sets: [SetChip], width: CGFloat) -> AnyView {
        AnyView(MeltSetChain(sets: sets, width: width, height: 44, ground: .strong))
    }
    func workoutsScreen(_ model: WorkoutsScreenModel) -> AnyView { AnyView(MeltWorkoutsScreen(model: model)) }
    func restTimer(_ model: RestTimerModel) -> AnyView { AnyView(MeltRestTimer(model: model)) }
    func finishScreen(_ model: FinishScreenModel) -> AnyView { AnyView(MeltFinishScreen(model: model)) }
    func historyScreen(_ model: HistoryScreenModel) -> AnyView { AnyView(MeltHistoryScreen(model: model)) }
    func workoutDetailScreen(_ model: WorkoutDetailModel) -> AnyView { AnyView(MeltWorkoutDetailScreen(model: model)) }
    func exercisesScreen(_ model: ExercisesScreenModel) -> AnyView { AnyView(MeltExercisesScreen(model: model)) }
    func exerciseScreen(_ model: ExerciseScreenModel) -> AnyView { AnyView(MeltExerciseScreen(model: model)) }
    func profileScreen(_ model: ProfileScreenModel) -> AnyView { AnyView(MeltProfileScreen(model: model)) }
    func chatBubbles(_ texts: [String]) -> AnyView { AnyView(MeltChatBubbles(texts: texts)) }
    func chatInput(_ model: ChatInputModel) -> AnyView { AnyView(MeltChatInput(model: model)) }

    func setRowColors(_ state: SetRowState) -> SetRowColors {
        let palette = tokens.palette
        switch state {
        case .done:
            return SetRowColors(fill: palette.accent, ink: palette.onAccent, ink2: Color(hex: 0x4A4546), check: palette.onAccent)
        case .current:
            return SetRowColors(fill: palette.surfaceStrong, ink: Color(hex: 0xF1EAE7), ink2: Color(hex: 0xDDD5D2), check: palette.accent)
        case .upcoming:
            return SetRowColors(fill: palette.surface, ink: palette.ink, ink2: palette.ink3, check: Color(hex: 0x8F8784))
        }
    }

    func setConnector(above: SetStackItem, below: SetStackItem) -> AnyView {
        let isMelted: (SetStackItem) -> Bool = { $0 == .set(.done) || $0 == .rest }
        return AnyView(MeltNeck(isJoined: isMelted(above) && isMelted(below)))
    }
}

// MARK: - Pieces

struct MeltBackground: View {
    var body: some View {
        ZStack {
            DesignSystem.Colors.background
            Image("melt_grain").resizable(resizingMode: .tile)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct MeltWordmark: View {
    let text: String
    let width: CGFloat
    var lineLimit = 3
    var maxFontSize: CGFloat = 130
    var color = DesignSystem.Colors.accent

    var body: some View {
        GooText(
            layout: GooTextLayout(
                lines: GooTextLayout.lines(for: text.lowercased(), limit: lineLimit), font: "YoungSerif-Regular",
                width: width, maxFontSize: maxFontSize, tracking: -0.08, leading: 0.74
            ),
            color: color,
            label: text
        )
        .accessibilityAddTraits(.isHeader)
    }
}

/// A photo from the 2:3 set, placed by width and offset on a 390 pt wide design, that fades
/// into the background colour.
struct MeltPhoto: View {
    let name: String
    let width: CGFloat
    let x: CGFloat
    let y: CGFloat
    /// Where the fade to the background starts and ends, in design points from the top.
    let fade: ClosedRange<CGFloat>

    var body: some View {
        GeometryReader { proxy in
            let scale = proxy.size.width / 390
            let background = DesignSystem.Colors.background
            let height = max(proxy.size.height, 1)
            Image(name)
                .resizable()
                .frame(width: width * scale, height: width * 1.5 * scale)
                .offset(x: x * scale, y: y * scale)
                .frame(width: proxy.size.width, height: height, alignment: .topLeading)
                .clipped()
                .overlay {
                    LinearGradient(stops: [
                        .init(color: background.opacity(0.45), location: 0),
                        .init(color: background.opacity(0), location: min(150 * scale / height, 1)),
                        .init(color: background.opacity(0), location: min(fade.lowerBound * scale / height, 1)),
                        .init(color: background, location: min(fade.upperBound * scale / height, 1))
                    ], startPoint: .top, endPoint: .bottom)
                }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct MeltTabBar: View {
    let model: TabBarModel

    private var ground: MeltGround { model.isOnAccent ? .accent : .background }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(model.items) { item in
                Button(action: item.action) {
                    VStack(spacing: 5) {
                        Image(systemName: item.icon)
                            .font(.system(size: 20, weight: item.isSelected ? .bold : .medium))
                            .frame(height: 24)
                        Text(item.label)
                            .font(DesignSystem.Typography.sans(12, weight: item.isSelected ? .bold : .medium))
                    }
                    .foregroundStyle(item.isSelected ? ground.ink : ground.ink2)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(item.isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 28)
        .background {
            LinearGradient(
                stops: [
                    .init(color: ground.fill.opacity(0), location: 0),
                    .init(color: ground.fill, location: 0.3)
                ],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
        .animation(.easeInOut(duration: 0.2), value: model.isOnAccent)
    }
}

/// Joins two finished pieces like a drop that hasn't quite separated. Grows from the middle.
struct MeltNeck: View {
    static let height: CGFloat = 12
    let isJoined: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NeckShape(width: isJoined ? 0.54 : 0)
            .fill(DesignSystem.Colors.accent)
            // Overlap the pieces a little, so no seam shows.
            .padding(.vertical, -0.5)
            .frame(height: Self.height)
            .animation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.72), value: isJoined)
            .accessibilityHidden(true)
    }
}

struct NeckShape: Shape {
    /// Narrowest width, as a fraction of the available width.
    var width: CGFloat

    var animatableData: CGFloat {
        get { width }
        set { width = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard width > 0.01 else { return Path() }
        let radius = rect.height / 2
        let half = rect.width * width / 2
        var path = Path()
        path.move(to: CGPoint(x: rect.midX - half - radius, y: rect.minY))
        path.addArc(center: CGPoint(x: rect.midX - half - radius, y: rect.midY), radius: radius,
                    startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
        path.addLine(to: CGPoint(x: rect.midX + half + radius, y: rect.maxY))
        path.addArc(center: CGPoint(x: rect.midX + half + radius, y: rect.midY), radius: radius,
                    startAngle: .degrees(90), endAngle: .degrees(270), clockwise: false)
        path.closeSubpath()
        return path
    }
}

struct MeltRestTimer: View {
    let model: RestTimerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                GooText(
                    layout: GooTextLayout(
                        lines: [model.time], font: ThemeTokens.melt.fonts.numeral,
                        width: 190, maxFontSize: 84, tracking: -0.03, leading: 1
                    ),
                    color: DesignSystem.Colors.onAccent,
                    label: "Rest, \(model.time) left",
                    melt: 0.018
                )
                Spacer()
                Button("Skip", action: model.skip)
                    .buttonStyle(.plain)
                    .font(DesignSystem.Typography.sans(17, weight: .bold))
                    .foregroundStyle(DesignSystem.Colors.accent)
                    .padding(.horizontal, 20)
                    .frame(height: 46)
                    .background(DesignSystem.Colors.onAccent, in: .capsule)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(DesignSystem.Colors.onAccent.opacity(0.22))
                    Capsule()
                        .fill(DesignSystem.Colors.onAccent)
                        .frame(width: max(12, proxy.size.width * model.remainingFraction))
                        .animation(.linear(duration: 0.5), value: model.remainingFraction)
                }
            }
            .frame(height: 12)
            .accessibilityHidden(true)
        }
        .padding(24)
        .background(DesignSystem.Colors.accent, in: .rect(cornerRadius: 40, style: .continuous))
    }
}

struct MeltWeeklyChart: View {
    let weeks: [WeekCount]
    private let height: CGFloat = 140

    var body: some View {
        let most = max(weeks.map(\.count).max() ?? 0, 4)
        let drop = height / CGFloat(most)
        VStack(alignment: .leading, spacing: 14) {
            Text("Workouts per week")
                .font(DesignSystem.Typography.sans(20, weight: .semibold))
                .foregroundStyle(DesignSystem.Colors.ink)

            HStack(alignment: .bottom, spacing: 0) {
                ForEach(Array(weeks.enumerated()), id: \.element.id) { index, week in
                    VStack(spacing: 6) {
                        Text("\(week.count)")
                            .font(DesignSystem.Typography.number(16))
                            .foregroundStyle(DesignSystem.Colors.ink)
                        if week.count > 0 {
                            MeltDrops(count: week.count, step: drop)
                                .fill(DesignSystem.Colors.accent)
                                .frame(width: min(drop, 34), height: CGFloat(week.count) * drop)
                        }
                        Text(index.isMultiple(of: 2) ? week.label : " ")
                            .font(DesignSystem.Typography.caption)
                            .foregroundStyle(DesignSystem.Colors.ink3)
                            .fixedSize()
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Week of \(week.label): \(week.count) workout\(week.count == 1 ? "" : "s")")
                }
            }
        }
    }
}

/// A stack of round drops, one per workout, joined by necks.
private struct MeltDrops: Shape {
    let count: Int
    let step: CGFloat

    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, step + 1) / 2
        let centers = (0..<count).map { CGPoint(x: rect.midX, y: rect.maxY - step * (CGFloat($0) + 0.5)) }
        var path = Path()
        for center in centers { path = path.union(.drop(at: center, radius: radius)) }
        for (lower, upper) in zip(centers, centers.dropFirst()) {
            path = path.union(.neck(from: upper, radius, to: lower, radius, waist: radius * 0.55, axis: .vertical))
        }
        return path
    }
}
