import SwiftUI

struct MeltWorkoutsScreen: View {
    let model: WorkoutsScreenModel

    var body: some View {
        GeometryReader { proxy in
            let scale = proxy.size.width / 390
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let next = model.templates.first {
                        hero(next, scale: scale, safeTop: proxy.safeAreaInsets.top)
                        ForEach(model.templates.dropFirst()) { row($0) }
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

    // MARK: Next workout

    private func hero(_ template: WorkoutsScreenModel.Template, scale: CGFloat, safeTop: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header(safeTop: safeTop)
            Spacer(minLength: 24)
            VStack(alignment: .leading, spacing: 12) {
                MeltWordmark(text: template.name, width: 310 * scale)
                    .id(template.id)
                Text(template.summary)
                    .font(DesignSystem.Typography.sans(17, weight: .semibold))
                    .foregroundStyle(DesignSystem.Colors.ink)
                    .padding(.leading, 2)
            }
            .padding(.horizontal, 22)
            .contentShape(Rectangle())
            .onTapGesture(perform: template.showDetails)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Shows the exercises")

            Button("Start workout", action: template.start)
                .buttonStyle(.primary)
                .padding(.horizontal, DesignSystem.Spacing.page)
                .padding(.top, 12)
        }
        .frame(minHeight: 578 * scale)
        .background(alignment: .top) { photo(template.kind) }
        .contextMenu { actions(template) }
        .padding(.bottom, 8)
    }

    private func photo(_ kind: WorkoutKind) -> MeltPhoto {
        switch kind {
        case .strength: return MeltPhoto(name: "melt_strength", width: 430, x: -10, y: -100, fade: 340...520)
        case .cardio: return MeltPhoto(name: "melt_cardio", width: 430, x: -20, y: -112, fade: 340...520)
        case .mobility: return MeltPhoto(name: "melt_mobility", width: 430, x: -14, y: -84, fade: 340...520)
        }
    }

    // MARK: Other workouts

    private func row(_ template: WorkoutsScreenModel.Template) -> some View {
        Button(action: template.showDetails) {
            HStack(spacing: 12) {
                Text(template.name)
                    .font(DesignSystem.Typography.display(28))
                    .tracking(-1.2)
                    .foregroundStyle(DesignSystem.Colors.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(template.exerciseCountLabel)
                    if let detail = template.averageDuration ?? template.lastDone { Text(detail) }
                }
                .font(DesignSystem.Typography.sans(15, weight: .semibold))
                .foregroundStyle(DesignSystem.Colors.ink3)
                .fixedSize()
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { actions(template) }
    }

    @ViewBuilder
    private func actions(_ template: WorkoutsScreenModel.Template) -> some View {
        Button("Start", systemImage: "play", action: template.start)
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

struct MeltFinishScreen: View {
    let model: FinishScreenModel
    @State private var isSettled = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let scale = proxy.size.width / 390
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 330 * scale)
                    title(width: proxy.size.width - 40)
                    VStack(spacing: 6) {
                        ForEach(model.stats) { stat in
                            line(stat.label, stat.value)
                        }
                    }
                    .padding(.top, 34)
                    if !model.records.isEmpty { records.padding(.top, 28) }
                }
                .padding(.horizontal, DesignSystem.Spacing.page)
                .padding(.bottom, 24)
                .background(alignment: .top) {
                    photo
                }
            }
            .ignoresSafeArea(edges: .top)
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom) {
                Button("Done", action: model.done)
                    .buttonStyle(.primary)
                    .padding(.horizontal, DesignSystem.Spacing.page)
                    .padding(.vertical, 8)
            }
        }
        .background(MeltBackground())
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 1.1)) { isSettled = true }
        }
    }

    private var photo: MeltPhoto {
        switch model.kind {
        case .strength: return MeltPhoto(name: "melt_finish", width: 468, x: -39, y: 0, fade: 330...560)
        case .cardio: return MeltPhoto(name: "melt_cardio", width: 500, x: -60, y: -130, fade: 330...560)
        case .mobility: return MeltPhoto(name: "melt_mobility", width: 500, x: -70, y: -90, fade: 330...560)
        }
    }

    /// Arrives as a blob and sets into the number.
    private func title(width: CGFloat) -> some View {
        VStack(alignment: .trailing, spacing: 8) {
            GooText(
                layout: GooTextLayout(
                    lines: [model.workoutCount.ordinalString], font: ThemeTokens.melt.fonts.numeral,
                    width: width, maxFontSize: 170, tracking: -0.055, leading: 1
                ),
                color: DesignSystem.Colors.accent,
                label: "\(model.workoutCount.ordinalString) workout",
                melt: isSettled || reduceMotion ? GooTextLayout.settled : 0.16
            )
            .accessibilityAddTraits(.isHeader)
            Text("workout")
                .font(DesignSystem.Typography.display(26))
                .tracking(-1.2)
                .foregroundStyle(DesignSystem.Colors.ink)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(DesignSystem.Typography.sans(20, weight: .semibold))
                .foregroundStyle(DesignSystem.Colors.ink3)
            Spacer()
            Text(value)
                .font(DesignSystem.Typography.number(34))
                .tracking(-1.4)
                .foregroundStyle(DesignSystem.Colors.ink)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }

    private var records: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Personal records")
                .font(DesignSystem.Typography.heading)
                .tracking(-0.8)
                .foregroundStyle(DesignSystem.Colors.ink)
                .padding(.horizontal, 4)
            ForEach(Array(model.records.enumerated()), id: \.offset) { _, record in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(record.exerciseName).font(DesignSystem.Typography.bodyBold)
                        Text(record.newBest).font(DesignSystem.Typography.number(16))
                    }
                    .foregroundStyle(DesignSystem.Colors.ink)
                    Spacer()
                    if let previous = record.previousBest {
                        Text("was \(previous)")
                            .font(DesignSystem.Typography.caption)
                            .foregroundStyle(DesignSystem.Colors.ink3)
                    }
                }
                .padding(DesignSystem.Spacing.md)
                .card()
            }
        }
    }
}

/// Reaches up behind the status bar, so its parent must place it at the top of the screen.
struct MeltProfileHeader: View {
    let model: ProfileHeaderModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(model.workoutCount.formatted()) workout\(model.workoutCount == 1 ? "" : "s")")
                Text("\(model.setCount.formatted()) set\(model.setCount == 1 ? "" : "s")")
            }
            .font(DesignSystem.Typography.sans(20, weight: .semibold))
            .foregroundStyle(DesignSystem.Colors.ink)
            .padding(.top, 58)
            Spacer(minLength: 20)
            MeltWordmark(text: model.name, width: 340, maxFontSize: 104)
        }
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity, minHeight: 330, alignment: .leading)
        .background(alignment: .top) {
            MeltPhoto(name: "melt_profile", width: 420, x: 0, y: -140, fade: 220...330)
        }
    }
}
