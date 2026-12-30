import SwiftUI

/// The selected workout fills the top. Tapping another one swaps the two.
struct MeltWorkoutsScreen: View {
    let model: WorkoutsScreenModel
    /// Set by swapping. Goes away with the screen, so the latest workout is on top again next time.
    @State private var order: [UUID] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var templates: [WorkoutsScreenModel.Template] {
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return model.templates.enumerated()
            .sorted { (rank[$0.element.id] ?? order.count, $0.offset) < (rank[$1.element.id] ?? order.count, $1.offset) }
            .map(\.element)
    }

    var body: some View {
        GeometryReader { proxy in
            let scale = proxy.size.width / 390
            let templates = templates
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let selected = templates.first {
                        hero(selected, scale: scale, safeTop: proxy.safeAreaInsets.top)
                        ForEach(templates.dropFirst()) { row($0, width: proxy.size.width) }
                    } else {
                        empty(safeTop: proxy.safeAreaInsets.top)
                    }
                    chatField.padding(.top, 14)
                    Color.clear.frame(height: DesignSystem.Spacing.tabBarClearance)
                }
            }
            .ignoresSafeArea(edges: .top)
        }
        .background(MeltBackground())
    }

    private func select(_ template: WorkoutsScreenModel.Template) {
        var next = templates.map(\.id)
        guard let index = next.firstIndex(of: template.id) else { return }
        next.swapAt(0, index)
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        withAnimation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.8)) { order = next }
    }

    private func header(safeTop: CGFloat) -> some View {
        HStack {
            Text("Workouts")
                .font(DesignSystem.Typography.sans(20, weight: .semibold))
                .foregroundStyle(DesignSystem.Colors.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button(action: model.newTemplate) {
                Image(systemName: "plus")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(DesignSystem.Colors.ink)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("New template")
        }
        .padding(.leading, 24)
        .padding(.trailing, 14)
        .padding(.top, safeTop)
    }

    // MARK: Selected workout

    private func hero(_ template: WorkoutsScreenModel.Template, scale: CGFloat, safeTop: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header(safeTop: safeTop)
            Spacer(minLength: 24)
            // Both workouts share this spot while they swap.
            ZStack(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 12) {
                    MeltWordmark(text: template.name, width: 310 * scale)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(template.exercises.joined(separator: ", "))
                            .foregroundStyle(DesignSystem.Colors.ink)
                        if !template.summary.isEmpty {
                            Text(template.summary).foregroundStyle(DesignSystem.Colors.ink2)
                        }
                    }
                    .font(DesignSystem.Typography.sans(17, weight: .semibold))
                    .padding(.leading, 2)
                }
                .id(template.id)
                .transition(.swap)
            }
            .padding(.horizontal, 22)

            HStack(spacing: 8) {
                Button("Start workout", action: template.start)
                    .buttonStyle(.primary)
                Menu { actions(template) } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(MeltGround.strong.ink)
                        .frame(width: 60, height: 60)
                        .background(MeltGround.strong.fill, in: .circle)
                }
                .accessibilityLabel("Edit or delete \(template.name)")
            }
            .padding(.horizontal, DesignSystem.Spacing.page)
            .padding(.top, 14)
        }
        .frame(minHeight: 578 * scale)
        .background(alignment: .top) {
            photo(template.kind)
                .id(template.kind)
                .transition(.opacity)
        }
        .padding(.bottom, 12)
    }

    private func photo(_ kind: WorkoutKind) -> MeltPhoto {
        switch kind {
        case .strength: return MeltPhoto(name: "melt_strength", width: 430, x: -10, y: -100, fade: 300...500)
        case .cardio: return MeltPhoto(name: "melt_cardio", width: 430, x: -20, y: -112, fade: 300...500)
        case .mobility: return MeltPhoto(name: "melt_mobility", width: 430, x: -14, y: -84, fade: 300...500)
        }
    }

    // MARK: Other workouts

    private func row(_ template: WorkoutsScreenModel.Template, width: CGFloat) -> some View {
        Button { select(template) } label: {
            HStack(spacing: 12) {
                MeltWordmark(
                    text: template.name, width: width - 150, lineLimit: 1, maxFontSize: 38,
                    color: DesignSystem.Colors.ink3
                )
                Spacer(minLength: 8)
                if let detail = template.averageDuration ?? template.lastDone {
                    Text(detail)
                        .font(DesignSystem.Typography.sans(16, weight: .semibold))
                        .foregroundStyle(DesignSystem.Colors.ink3)
                        .fixedSize()
                }
            }
            .padding(.horizontal, 24)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Moves it to the top, ready to start")
        .contextMenu {
            Button("Start", systemImage: "play", action: template.start)
            actions(template)
        }
        .transition(.opacity)
    }

    @ViewBuilder
    private func actions(_ template: WorkoutsScreenModel.Template) -> some View {
        Button("Edit", systemImage: DesignSystem.Icon.edit, action: template.edit)
        Button("Delete", systemImage: DesignSystem.Icon.delete, role: .destructive, action: template.delete)
    }

    private func empty(safeTop: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header(safeTop: safeTop)
            Spacer()
            Text("No templates yet. Make one, or describe a workout to start.")
                .font(DesignSystem.Typography.sans(17, weight: .semibold))
                .foregroundStyle(DesignSystem.Colors.ink)
                .padding(.horizontal, 24)
        }
        .frame(height: 420)
        .background(alignment: .top) { photo(.strength) }
    }

    private var chatField: some View {
        Button(action: model.openChat) {
            HStack {
                Text("Describe a workout")
                Spacer()
                Image(systemName: "arrow.up").font(.system(size: 17, weight: .bold))
            }
            .font(DesignSystem.Typography.bodyBold)
            .foregroundStyle(DesignSystem.Colors.ink)
            .padding(.horizontal, 20)
            .frame(height: 50)
            .background(DesignSystem.Colors.surface, in: .capsule)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, DesignSystem.Spacing.page)
    }
}

private extension AnyTransition {
    /// Grows out of the list below, or shrinks back into it.
    static var swap: AnyTransition {
        .scale(scale: 0.3, anchor: .bottomLeading)
            .combined(with: .offset(y: 190))
            .combined(with: .opacity)
    }
}
