import SwiftUI
import SwiftData

/// Describe a workout in plain words, get a filled-in draft back, then apply it.
struct WorkoutChatView: View {
    @Environment(WorkoutChatService.self) private var chat
    @Environment(WorkoutSessionManager.self) private var sessionManager
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var applyError: String?
    @FocusState private var isInputFocused: Bool

    private static let bottomID = "bottom"

    private var examples: [String] {
        if sessionManager.isWorkoutInProgress {
            return ["Add 3 sets of 12 lateral raises at 15", "Finish me off with 10 minutes on the bike"]
        }
        return [
            "Bench 3x10 at 135, then dumbbell rows 3x12 at 50",
            "Same as my last workout, but 5 lb heavier",
            "This morning I ran 3 miles in 30 minutes"
        ]
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: DesignSystem.Spacing.gapCard) {
                        if chat.messages.isEmpty {
                            emptyState
                        }
                        ForEach(chat.messages) { message in
                            bubble(for: message)
                        }
                        if chat.isSending {
                            HStack(spacing: DesignSystem.Spacing.sm) {
                                ProgressView()
                                Text("Laying it out…")
                                    .font(DesignSystem.Typography.italicBody)
                                    .foregroundStyle(DesignSystem.Colors.ink2)
                            }
                        }
                        if let error = chat.errorMessage {
                            errorRow(error)
                        }
                        if let draft = chat.draft {
                            WorkoutDraftCard(draft: draft)
                            if !chat.isSending {
                                actions(for: draft)
                            }
                        }
                        Color.clear.frame(height: 1).id(Self.bottomID)
                    }
                    .padding(DesignSystem.Spacing.padCardOuter)
                }
                .scrollDismissesKeyboard(.interactively)
                .onAppear { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
                .onChange(of: chat.messages) { scrollToBottom(proxy) }
                .onChange(of: chat.isSending) { scrollToBottom(proxy) }
            }
            .safeAreaInset(edge: .bottom) { inputBar }
            .brickWallBackground()
            .navigationTitle(sessionManager.isWorkoutInProgress ? "Add to Workout" : "Describe a Workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DesignSystem.Colors.bg, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .font(DesignSystem.Typography.button)
                        .foregroundStyle(DesignSystem.Colors.ink2)
                }
                ToolbarItem(placement: .primaryAction) {
                    if !chat.messages.isEmpty {
                        Button("Start over") { chat.reset() }
                            .font(DesignSystem.Typography.button)
                            .foregroundStyle(DesignSystem.Colors.brick2)
                    }
                }
            }
            .alert("Couldn't save", isPresented: Binding(
                get: { applyError != nil },
                set: { if !$0 { applyError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(applyError ?? "")
            }
            .onAppear {
                if chat.messages.isEmpty { isInputFocused = true }
            }
        }
    }

    // MARK: - Conversation

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: DesignSystem.Spacing.sm) {
            Text("Say what you're doing, or what you did. Exercises you don't have yet get created for you.")
                .font(DesignSystem.Typography.body)
                .foregroundStyle(DesignSystem.Colors.ink2)
                .padding(.bottom, DesignSystem.Spacing.xs)
            ForEach(examples, id: \.self) { example in
                Button {
                    input = example
                    isInputFocused = true
                } label: {
                    Text(example)
                        .font(DesignSystem.Typography.italicBody)
                        .foregroundStyle(DesignSystem.Colors.ink)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .chatCard()
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func bubble(for message: WorkoutChatMessage) -> some View {
        let isUser = message.role == .user
        return Text(message.text)
            .font(DesignSystem.Typography.body)
            .foregroundStyle(isUser ? DesignSystem.Colors.brickText : DesignSystem.Colors.ink)
            .textSelection(.enabled)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(isUser ? DesignSystem.Colors.brick2 : DesignSystem.Colors.card)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(isUser ? .leading : .trailing, DesignSystem.Spacing.xxl)
            .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
    }

    private func errorRow(_ error: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(error)
                .font(DesignSystem.Typography.body)
                .foregroundStyle(DesignSystem.Colors.ink)
            Spacer()
            Button("Try again") {
                chat.retry(activeWorkout: sessionManager.activeWorkout, context: modelContext)
            }
            .font(DesignSystem.Typography.button)
            .foregroundStyle(DesignSystem.Colors.brick2)
        }
        .padding(12)
        .chatCard()
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: DesignSystem.Spacing.sm) {
            TextField(
                "Describe your workout",
                text: $input,
                prompt: Text(chat.draft == nil ? "Describe your workout" : "Change something")
                    .foregroundStyle(DesignSystem.Colors.ink3),
                axis: .vertical
            )
            .lineLimit(1...6)
            .font(DesignSystem.Typography.sans(16))
            .foregroundStyle(DesignSystem.Colors.ink)
            .focused($isInputFocused)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .chatCard()

            Button(action: send) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(canSend ? DesignSystem.Colors.brickText : DesignSystem.Colors.ink3)
                    .frame(width: 44, height: 44)
                    .background(canSend ? DesignSystem.Colors.brick2 : DesignSystem.Colors.bgDeeper)
                    .clipShape(RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.button, style: .continuous))
            }
            .disabled(!canSend)
            .accessibilityLabel("Send")
        }
        .padding(.horizontal, DesignSystem.Spacing.padCardOuter)
        .padding(.vertical, 10)
        .background(DesignSystem.Colors.bg)
    }

    private var canSend: Bool {
        !chat.isSending && !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func send() {
        chat.send(input, activeWorkout: sessionManager.activeWorkout, context: modelContext)
        input = ""
        isInputFocused = false
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        // Wait a tick so the new rows are laid out before scrolling to them.
        DispatchQueue.main.async {
            withAnimation { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
        }
    }

    // MARK: - Applying the draft

    @ViewBuilder
    private func actions(for draft: WorkoutDraft) -> some View {
        switch draft.action {
        case .start, .addToActive:
            // Follow the live session, not the draft: a workout may have started
            // or finished since the draft was made.
            if sessionManager.isWorkoutInProgress {
                primaryButton("Add to workout") { addToActive(draft) }
            } else {
                primaryButton("Start workout") { start(draft) }
            }
            templateButton(for: draft)
        case .log:
            primaryButton("Log workout") { log(draft) }
            templateButton(for: draft)
        case .template:
            if chat.savedTemplateId == nil {
                primaryButton(draft.templateId == nil ? "Save template" : "Update template") { saveTemplate(draft) }
            } else {
                savedLabel
                if !sessionManager.isWorkoutInProgress {
                    primaryButton("Start workout") { start(draft) }
                }
            }
        case .exercises:
            let count = draft.exercises.filter(\.isNew).count
            primaryButton(count == 1 ? "Add exercise" : "Add \(count) exercises") { createExercises(draft) }
        }
    }

    @ViewBuilder
    private func templateButton(for draft: WorkoutDraft) -> some View {
        if chat.savedTemplateId == nil {
            Button { saveTemplate(draft) } label: {
                Text("Save as template")
                    .font(DesignSystem.Typography.buttonLarge)
                    .foregroundStyle(DesignSystem.Colors.brick2)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .chatCard()
            }
            .buttonStyle(.plain)
        } else {
            savedLabel
        }
    }

    private var savedLabel: some View {
        Label("Saved to your templates", systemImage: DesignSystem.Icon.checkmark)
            .font(DesignSystem.Typography.button)
            .foregroundStyle(DesignSystem.Colors.ink2)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
    }

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(DesignSystem.Typography.buttonLarge)
                .foregroundStyle(DesignSystem.Colors.brickText)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(BrickButtonBackground(cornerRadius: 8))
                .mortarShadow()
        }
    }

    private func start(_ draft: WorkoutDraft) {
        let templateId = chat.savedTemplateId
        attempt {
            try sessionManager.startWorkout(from: draft, templateId: templateId, context: modelContext)
            finish()
        }
    }

    private func addToActive(_ draft: WorkoutDraft) {
        guard let workout = sessionManager.activeWorkout else { return }
        attempt {
            try WorkoutDraftService.insertExercises(from: draft, into: workout, in: modelContext)
            try modelContext.save()
            sessionManager.syncLiveActivityState()
            finish()
        }
    }

    private func log(_ draft: WorkoutDraft) {
        attempt {
            let workout = try WorkoutDraftService.logWorkout(from: draft, in: modelContext)
            try modelContext.save()
            if let syncService = sessionManager.syncService {
                Task { await syncService.uploadWorkout(workout) }
            }
            finish()
        }
    }

    private func saveTemplate(_ draft: WorkoutDraft) {
        attempt {
            let template = try WorkoutDraftService.saveTemplate(from: draft, in: modelContext)
            try modelContext.save()
            chat.savedTemplateId = template.id
        }
    }

    private func createExercises(_ draft: WorkoutDraft) {
        attempt {
            _ = try WorkoutDraftService.resolveExercises(for: draft, in: modelContext)
            try modelContext.save()
            finish()
        }
    }

    private func attempt(_ work: () throws -> Void) {
        do {
            try work()
        } catch {
            modelContext.rollback()
            applyError = error.localizedDescription
        }
    }

    private func finish() {
        dismiss()
        chat.reset()
    }
}

// MARK: - Draft card

struct WorkoutDraftCard: View {
    let draft: WorkoutDraft

    private var subtitle: String {
        let sets = draft.exercises.reduce(0) { $0 + $1.sets.count }
        var parts = ["\(draft.exercises.count) exercise\(draft.exercises.count == 1 ? "" : "s")"]
        if sets > 0 { parts.append("\(sets) set\(sets == 1 ? "" : "s")") }
        if let date = draft.performedDate {
            parts.append(date.formatted(.dateTime.weekday().month().day().hour().minute()))
        }
        if let minutes = draft.durationMinutes { parts.append("\(minutes) min") }
        return parts.joined(separator: " \u{00B7} ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(draft.name)
                    .font(DesignSystem.Typography.h2Display)
                    .foregroundStyle(DesignSystem.Colors.ink)
                Text(subtitle)
                    .font(DesignSystem.Typography.helper12)
                    .foregroundStyle(DesignSystem.Colors.ink3)
                if let notes = draft.notes, !notes.isEmpty {
                    Text(notes)
                        .font(DesignSystem.Typography.italicBody)
                        .foregroundStyle(DesignSystem.Colors.ink2)
                        .padding(.top, 3)
                }
            }

            ForEach(Array(draft.exercises.enumerated()), id: \.offset) { _, exercise in
                HStack(alignment: .top, spacing: 10) {
                    Image(exercise.bodyPart.iconAsset)
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(DesignSystem.Colors.ink3)
                        .frame(width: 22, height: 22)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(exercise.name)
                                .font(DesignSystem.Typography.sans(14, weight: .semibold))
                                .foregroundStyle(DesignSystem.Colors.ink)
                            if exercise.isNew {
                                Text("New")
                                    .font(DesignSystem.Typography.helper)
                                    .foregroundStyle(DesignSystem.Colors.brick2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .overlay(Capsule().stroke(DesignSystem.Colors.brick2, lineWidth: 1))
                            }
                        }
                        Text(exercise.equipmentType.displayName)
                            .font(DesignSystem.Typography.helper)
                            .foregroundStyle(DesignSystem.Colors.ink3)
                        ForEach(Array(exercise.sets.summaryLines.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(DesignSystem.Typography.mono(13))
                                .foregroundStyle(DesignSystem.Colors.ink2)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DesignSystem.Spacing.padCardInner)
        .chatCard(cornerRadius: DesignSystem.CornerRadius.card)
    }
}

// MARK: - Entry point

/// Field-shaped button that opens the chat.
struct WorkoutChatButton: View {
    let title: String
    @State private var showChat = false

    var body: some View {
        Button { showChat = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "text.bubble")
                    .font(.system(size: 15))
                    .foregroundStyle(DesignSystem.Colors.brick2)
                Text(title)
                    .font(DesignSystem.Typography.body)
                    .foregroundStyle(DesignSystem.Colors.ink2)
                Spacer()
            }
            .padding(14)
            .chatCard(cornerRadius: DesignSystem.CornerRadius.card)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showChat) { WorkoutChatView() }
    }
}

private extension View {
    func chatCard(cornerRadius: CGFloat = 10) -> some View {
        self
            .background(DesignSystem.Colors.card)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(DesignSystem.Colors.cardEdge, lineWidth: 1)
            }
            .contentShape(Rectangle())
    }
}
