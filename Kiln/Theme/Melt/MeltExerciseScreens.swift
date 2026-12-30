import SwiftUI

struct MeltExercisesScreen: View {
    let model: ExercisesScreenModel
    @State private var isSearching = false
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    header(width: proxy.size.width)
                    ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                        row(item, next: index + 1 < model.items.count ? model.items[index + 1] : nil)
                    }
                    if model.items.isEmpty {
                        Text(isSearching ? "No exercise has that name." : "Exercises show up here once you've done them.")
                            .font(DesignSystem.Typography.sans(17, weight: .semibold))
                            .foregroundStyle(DesignSystem.Colors.ink3)
                            .padding(.horizontal, 24)
                    }
                    Color.clear.frame(height: DesignSystem.Spacing.tabBarClearance)
                }
                .padding(.top, 14)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .background(MeltBackground())
        .onAppear { isSearching = !model.search.wrappedValue.isEmpty }
    }

    private func header(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                MeltWordmark(text: "Exercises", width: width - 110, lineLimit: 1)
                Spacer()
                Button(action: toggleSearch) {
                    Image(systemName: isSearching ? "xmark" : "magnifyingglass")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(DesignSystem.Colors.ink)
                        .frame(width: 48, height: 48)
                        .background(DesignSystem.Colors.surface, in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isSearching ? "Close search" : "Search exercises")
            }
            if isSearching {
                TextField("Search exercises", text: model.search, prompt: Text("Name").foregroundStyle(DesignSystem.Colors.ink3))
                    .font(DesignSystem.Typography.sans(18, weight: .semibold))
                    .foregroundStyle(DesignSystem.Colors.ink)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused($isSearchFocused)
                    .padding(.horizontal, 20)
                    .frame(height: 50)
                    .background(DesignSystem.Colors.surface, in: .capsule)
            } else {
                Text("Bigger drops are the ones you do most.")
                    .font(DesignSystem.Typography.sans(16, weight: .semibold))
                    .foregroundStyle(DesignSystem.Colors.ink3)
            }
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 14)
    }

    private func toggleSearch() {
        model.search.wrappedValue = ""
        isSearching.toggle()
        isSearchFocused = isSearching
    }

    private func radius(_ item: ExercisesScreenModel.Item) -> CGFloat {
        15 + 15 * CGFloat(item.count) / CGFloat(max(model.highestCount, 1))
    }

    private func row(_ item: ExercisesScreenModel.Item, next: ExercisesScreenModel.Item?) -> some View {
        let radius = radius(item)
        return Button(action: item.open) {
            HStack(spacing: 14) {
                Text("\(item.count)")
                    .font(DesignSystem.Typography.number(8 + radius * 0.42))
                    .foregroundStyle(DesignSystem.Colors.onAccent)
                    .frame(width: 60, height: 62)
                    .background {
                        SpineDrop(radius: radius, nextRadius: next.map { self.radius($0) })
                            .fill(DesignSystem.Colors.accent)
                    }
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name)
                        .font(DesignSystem.Typography.sans(22, weight: .bold))
                        .tracking(-0.8)
                        .foregroundStyle(DesignSystem.Colors.ink)
                        .lineLimit(item.equipment == nil ? 2 : 1)
                        .minimumScaleFactor(0.8)
                        .multilineTextAlignment(.leading)
                    if let equipment = item.equipment {
                        Text(equipment)
                            .font(DesignSystem.Typography.caption)
                            .foregroundStyle(DesignSystem.Colors.ink3)
                    }
                }
                Spacer(minLength: 8)
                if let best = item.best {
                    Text(best)
                        .font(DesignSystem.Typography.number(16, weight: .semibold))
                        .foregroundStyle(DesignSystem.Colors.ink3)
                        .fixedSize()
                }
            }
            .frame(height: 62)
            .padding(.leading, 18)
            .padding(.trailing, 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement()
        .accessibilityLabel([item.name, item.equipment, "done \(item.count) times", item.best.map { "best \($0)" }]
            .compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, item.open)
    }
}

/// One drop of the spine, with the neck down to the next row's drop.
private struct SpineDrop: Shape {
    let radius: CGFloat
    let nextRadius: CGFloat?

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let drop = Path.drop(at: center, radius: radius)
        guard let nextRadius else { return drop }
        let next = CGPoint(x: center.x, y: center.y + rect.height)
        return drop.union(.neck(from: center, radius, to: next, nextRadius, waist: 6, axis: .vertical))
    }
}

struct MeltExerciseScreen: View {
    let model: ExerciseScreenModel
    @State private var selection: ChartPoint?

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header(width: proxy.size.width)
                    if model.sessions.isEmpty {
                        Text("Do this exercise in a workout to see how it goes over time.")
                            .font(DesignSystem.Typography.sans(17, weight: .semibold))
                            .foregroundStyle(DesignSystem.Colors.ink)
                            .padding(24)
                    } else {
                        landscape(width: proxy.size.width)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: proxy.size.height + proxy.safeAreaInsets.bottom, alignment: .topLeading)
            }
        }
        .background(MeltBackground())
        .tabBarOnAccent(!model.sessions.isEmpty)
    }

    private func header(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            MeltWordmark(text: model.name, width: width - 50, lineLimit: 3, maxFontSize: 90)
            Text(model.summary)
                .foregroundStyle(DesignSystem.Colors.ink)
                .padding(.top, 18)
            Button(action: model.editNote) {
                Text(model.note ?? "Add a note")
                    .foregroundStyle(DesignSystem.Colors.ink3)
                    .multilineTextAlignment(.leading)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Edits the note")
        }
        .font(DesignSystem.Typography.sans(17, weight: .semibold))
        .padding(.horizontal, 22)
        .padding(.top, 4)
    }

    private func landscape(width: CGFloat) -> some View {
        let height: CGFloat = model.points.isEmpty ? 40 : 190
        let curve = HillCurve(points: model.points, size: CGSize(width: width, height: height))
        let ground = MeltGround.accent
        return VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                MeltHill(points: model.points, fill: ground.fill, marker: ground.ink, height: height, selection: $selection)
                if let last = model.points.last {
                    if model.points.count > 1 {
                        Text(model.formatValue(model.points[0].value))
                            .font(DesignSystem.Typography.number(20))
                            .offset(x: 24, y: curve.top(from: 0, to: 100) - 30)
                    }
                    Text(model.formatValue(last.value))
                        .font(DesignSystem.Typography.number(30))
                        .tracking(-1.2)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.trailing, 18)
                        .offset(y: curve.top(from: width - 130, to: width) - 42)
                }
            }
            .foregroundStyle(DesignSystem.Colors.ink)
            .allowsHitTesting(true)
            .padding(.top, 48)

            VStack(alignment: .leading, spacing: 0) {
                if !model.points.isEmpty {
                    Text(selection.map { "\(model.formatValue($0.value)) on \($0.date.formatted(.dateTime.month(.wide).day().year()))" } ?? model.progressTitle)
                        .font(DesignSystem.Typography.sans(17, weight: .bold))
                        .foregroundStyle(ground.ink)
                    MeltDateScale(points: model.points, color: ground.ink2)
                        .padding(.top, 14)
                }
                LazyVStack(spacing: 16) {
                    ForEach(model.sessions) { session in
                        HStack(alignment: .top, spacing: 8) {
                            Text(label(session.date))
                                .font(DesignSystem.Typography.sans(16, weight: .semibold))
                                .foregroundStyle(ground.ink2)
                                .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
                            MeltSetChain(
                                sets: session.sets, width: width - 168, height: 42,
                                ground: .onAccent, captionColor: ground.ink2
                            )
                            .frame(width: width - 168, alignment: .trailing)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.top, 20)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, DesignSystem.Spacing.tabBarClearance)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // Continues below the end, for when the list bounces.
            .background(ground.fill.padding(.top, -0.5).padding(.bottom, -900))
        }
    }

    private func label(_ date: Date) -> String {
        Calendar.current.isDate(date, equalTo: .now, toGranularity: .year)
            ? date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
            : date.formatted(.dateTime.month(.abbreviated).day().year())
    }
}
