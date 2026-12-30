import SwiftUI

struct MeltProfileScreen: View {
    let model: ProfileScreenModel
    @State private var isAccentBehindTabBar = false

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header(width: proxy.size.width)
                    MeltWeeklyChart(weeks: model.weeks)
                        .padding(.horizontal, 24)
                        .padding(.top, 24)
                    graphsHeader.padding(.top, 36)
                    ForEach(Array(model.graphs.enumerated()), id: \.element.id) { index, graph in
                        MeltGraph(graph: graph, width: proxy.size.width, ground: ground(index), hill: ground(index + 1))
                    }
                    settings(ground(model.graphs.count))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .ignoresSafeArea(edges: .top)
        }
        .background(MeltBackground())
        .tabBarOnAccent(isAccentBehindTabBar)
    }

    /// Each graph stands on the hill of the one above it. The last hill is the accent colour.
    private func ground(_ index: Int) -> MeltGround {
        if index == 0 { return .background }
        if index == model.graphs.count { return .accent }
        return index.isMultiple(of: 2) ? .surface : .strong
    }

    private func header(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(model.workoutCount.formatted()) workout\(model.workoutCount == 1 ? "" : "s")")
                Text("\(model.setCount.formatted()) set\(model.setCount == 1 ? "" : "s")")
            }
            .font(DesignSystem.Typography.sans(20, weight: .semibold))
            .foregroundStyle(DesignSystem.Colors.ink)
            .padding(.top, 58)
            Spacer(minLength: 20)
            MeltWordmark(text: model.name, width: width - 50, maxFontSize: 104)
        }
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity, minHeight: 330, alignment: .leading)
        .background(alignment: .top) {
            MeltPhoto(name: "melt_profile", width: 420, x: 0, y: -140, fade: 220...330)
        }
    }

    private var graphsHeader: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Your graphs")
                    .font(DesignSystem.Typography.sans(20, weight: .semibold))
                    .foregroundStyle(DesignSystem.Colors.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: model.newGraph) {
                    Image(systemName: "plus")
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(DesignSystem.Colors.ink)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("New graph")
            }
            if model.graphs.isEmpty {
                Text("Add one to follow an exercise over time.")
                    .font(DesignSystem.Typography.sans(16, weight: .semibold))
                    .foregroundStyle(DesignSystem.Colors.ink3)
            }
        }
        .padding(.leading, 24)
        .padding(.trailing, 14)
    }

    private func settings(_ ground: MeltGround) -> some View {
        let hasHill = !model.graphs.isEmpty
        return VStack(alignment: .leading, spacing: 0) {
            Menu {
                ForEach(model.sounds) { sound in
                    Button(action: sound.select) {
                        if sound.isSelected { Label(sound.name, systemImage: "checkmark") } else { Text(sound.name) }
                    }
                }
            } label: {
                line("bell", "Rest timer sound", detail: model.sounds.first(where: \.isSelected)?.name, ground)
            }
            line("icloud", model.syncStatus, ground)
                .accessibilityElement(children: .combine)
            Button(action: model.logOut) { line("rectangle.portrait.and.arrow.right", "Log out", ground) }
                .buttonStyle(.plain)
        }
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .padding(.bottom, DesignSystem.Spacing.tabBarClearance)
        .background {
            if hasHill {
                ground.fill.padding(.top, -0.5).padding(.bottom, -900)
                GeometryReader { proxy in
                    let top = proxy.frame(in: .global).minY
                    Color.clear.onChange(of: top < UIScreen.main.bounds.height - 90, initial: true) { _, isBehind in
                        isAccentBehindTabBar = isBehind
                    }
                }
            }
        }
    }

    private func line(_ icon: String, _ title: String, detail: String? = nil, _ ground: MeltGround) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .bold))
                .frame(width: 26)
                .accessibilityHidden(true)
            Text(title)
            Spacer()
            if let detail { Text(detail).foregroundStyle(ground.ink2) }
        }
        .font(DesignSystem.Typography.sans(19, weight: .bold))
        .tracking(-0.6)
        .foregroundStyle(ground.ink)
        .frame(minHeight: 50)
        .contentShape(Rectangle())
    }
}

/// One exercise over time. Hold and drag along the hill to read earlier values.
private struct MeltGraph: View {
    let graph: ProfileScreenModel.Graph
    let width: CGFloat
    let ground: MeltGround
    let hill: MeltGround
    @State private var selection: ChartPoint?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                title
                value
            }
            .padding(.leading, 24)
            .padding(.trailing, 14)
            .padding(.top, 20)
            MeltHill(
                points: graph.points, fill: hill.fill, marker: hill.ink,
                height: graph.points.isEmpty ? 40 : 160, selection: $selection
            )
            .padding(.top, 8)
            MeltDateScale(points: graph.points, color: hill.ink2)
                .padding(.horizontal, 24)
                .padding(.top, 6)
                .padding(.bottom, 14)
                .frame(maxWidth: .infinity)
                .background(hill.fill.padding(.top, -0.5))
        }
        .background { if ground.fill != DesignSystem.Colors.background { ground.fill.padding(.top, -0.5) } }
    }

    private var title: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(graph.exerciseName)
                    .font(DesignSystem.Typography.sans(28, weight: .bold))
                    .tracking(-1.2)
                    .foregroundStyle(ground.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Text(graph.metric)
                    .font(DesignSystem.Typography.sans(16, weight: .semibold))
                    .foregroundStyle(ground.ink2)
            }
            Spacer(minLength: 8)
            Menu {
                ForEach(graph.ranges) { range in
                    Button(action: range.select) {
                        if range.isSelected { Label(range.id, systemImage: "checkmark") } else { Text(range.id) }
                    }
                }
            } label: {
                Text(graph.ranges.first(where: \.isSelected)?.id ?? "")
                    .font(DesignSystem.Typography.sans(16, weight: .bold))
                    .foregroundStyle(ground.ink)
                    .padding(.horizontal, 8)
                    .frame(minWidth: 44, minHeight: 44)
                    .fixedSize()
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Time range: \(graph.ranges.first(where: \.isSelected)?.id ?? "none")")
            Menu {
                Button("Edit", systemImage: DesignSystem.Icon.edit, action: graph.edit)
                Button("Delete", systemImage: DesignSystem.Icon.delete, role: .destructive, action: graph.delete)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(ground.ink)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Edit or delete the \(graph.exerciseName) graph")
        }
    }

    @ViewBuilder
    private var value: some View {
        if let shown = selection ?? graph.points.last {
            let number = Int(shown.value.rounded()).formatted()
            HStack(alignment: .bottom, spacing: 8) {
                GooText(
                    layout: GooTextLayout(
                        lines: [number], font: ThemeTokens.melt.fonts.numeral,
                        width: width - 170, maxFontSize: 52, tracking: -0.03, leading: 1
                    ),
                    color: ground.ink,
                    label: "\(number) \(graph.unit)"
                )
                Text(detail(for: shown))
                    .font(DesignSystem.Typography.sans(17, weight: .semibold))
                    .foregroundStyle(ground.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        } else {
            Text("Nothing logged in this time range")
                .font(DesignSystem.Typography.sans(17, weight: .semibold))
                .foregroundStyle(ground.ink)
        }
    }

    /// The unit, then the date while holding, otherwise the change since the first point.
    private func detail(for point: ChartPoint) -> String {
        if selection != nil {
            return "\(graph.unit), \(point.date.formatted(.dateTime.month(.abbreviated).day().year()))"
        }
        guard graph.points.count > 1, let first = graph.points.first?.value, first > 0 else { return graph.unit }
        let percent = Int(((point.value - first) / first * 100).rounded())
        if percent == 0 { return graph.unit }
        return "\(graph.unit), \(percent > 0 ? "up" : "down") \(abs(percent))%"
    }
}
