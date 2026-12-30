import SwiftUI
import SwiftData

/// Say what you want in plain words, check what it prepared, then apply it.
struct WorkoutChatView: View {
    @Environment(WorkoutChatService.self) private var chat
    @Environment(WorkoutSessionManager.self) private var sessionManager
    @Environment(AlertSoundService.self) private var alertSounds
    @Environment(AuthService.self) private var authService
    @Environment(\.modelContext) private var modelContext
    @State private var input = ""
    @FocusState private var isInputFocused: Bool

    private static let bottomID = "bottom"

    private var examples: [String] {
        if sessionManager.isWorkoutInProgress {
            return [
                "Done, got 8 reps",
                "Drop the rest of my sets by 10 lb",
                "Add 3 sets of 12 lateral raises at 15"
            ]
        }
        return [
            "Bench 3x10 at 135, then dumbbell rows 3x12 at 50",
            "Same as my last workout, but 5 lb heavier",
            "Yesterday at 7am I ran 3 miles in 30 minutes",
            "Add pull ups to one of my templates"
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
                        if !chat.changes.isEmpty {
                            ChatChangesCard(changes: chat.changes)
                        }
                        if let draft = chat.draft {
                            WorkoutDraftCard(draft: draft)
                        }
                        if chat.hasPending, !chat.isSending {
                            actions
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
            .navigationTitle("Chat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DesignSystem.Colors.bg, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { chat.dismiss() }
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
            .alert("Couldn't apply that", isPresented: Binding(
                get: { chat.applyError != nil },
                set: { if !$0 { chat.applyError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(chat.applyError ?? "")
            }
            .onAppear {
                if chat.messages.isEmpty { isInputFocused = true }
            }
        }
    }

    // MARK: - Conversation

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: DesignSystem.Spacing.sm) {
            Text("Tell me what you're doing, what you did, or what to change. I can do anything you can do in Kiln, and nothing changes until you tap to apply it.")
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

    @ViewBuilder
    private func bubble(for message: WorkoutChatMessage) -> some View {
        if message.role == .event {
            Text(message.text)
                .font(DesignSystem.Typography.helper12)
                .foregroundStyle(DesignSystem.Colors.ink2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        } else {
            spokenBubble(message.text, isUser: message.role == .user)
        }
    }

    private func spokenBubble(_ text: String, isUser: Bool) -> some View {
        Text(text)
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
                chat.retry(snapshot: makeSnapshot)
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
                "Message",
                text: $input,
                prompt: Text(chat.hasPending ? "Change something" : "What do you want to do?")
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
        chat.send(input, snapshot: makeSnapshot)
        input = ""
        isInputFocused = false
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        // Wait a tick so the new rows are laid out before scrolling to them.
        DispatchQueue.main.async {
            withAnimation { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
        }
    }

    private func makeSnapshot() -> ChatSnapshot {
        ChatSnapshotBuilder.make(
            context: modelContext,
            activeWorkout: sessionManager.activeWorkout,
            restTimerRunning: sessionManager.restTimer.isRunning,
            alertSound: alertSounds.selected,
            refs: chat.refs
        )
    }

    // MARK: - Applying

    private var actions: some View {
        VStack(spacing: DesignSystem.Spacing.sm) {
            Button { apply(asTemplate: false) } label: {
                Text(applyTitle)
                    .font(DesignSystem.Typography.buttonLarge)
                    .foregroundStyle(DesignSystem.Colors.brickText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(BrickButtonBackground(cornerRadius: 8))
                    .mortarShadow()
            }
            if let draft = chat.draft, draft.action != .template, chat.changes.isEmpty {
                secondaryButton("Save as template") { apply(asTemplate: true) }
            }
            secondaryButton("Cancel") { chat.clearPending(note: "Cancelled. Nothing was changed.") }
        }
    }

    private var applyTitle: String {
        guard let draft = chat.draft else {
            guard chat.changes.count == 1 else { return "Apply \(chat.changes.count) changes" }
            switch chat.changes[0].op {
            case .startTemplate: return "Start workout"
            case .finishWorkout, .finishAndUpdateTemplate: return "Finish workout"
            case .discardWorkout: return "Discard workout"
            case .deleteWorkout, .deleteExercise, .deleteTemplate, .deleteChart: return "Delete"
            case .mergeExercise: return "Merge"
            case .logOut: return "Log out"
            default: return "Apply"
            }
        }
        guard chat.changes.isEmpty else { return "Apply everything" }
        switch draft.action {
        case .start: return "Start workout"
        case .log: return "Log workout"
        case .template: return "Save template"
        }
    }

    private func secondaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(DesignSystem.Typography.buttonLarge)
                .foregroundStyle(DesignSystem.Colors.brick2)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .chatCard()
        }
        .buttonStyle(.plain)
    }

    private func apply(asTemplate: Bool) {
        isInputFocused = false
        let draft = chat.draft, changes = chat.changes
        let applier = ChatChangeApplier(
            context: modelContext, session: sessionManager, alertSounds: alertSounds, refs: chat.refs,
            logOut: { [sessionManager, authService] in
                if sessionManager.activeWorkout != nil { sessionManager.reset() }
                authService.logout()
            }
        )
        do {
            // Before closing anything, so a refusal is shown right here.
            try applier.validate(changes)
            let endsSession = changes.contains { [.finishWorkout, .finishAndUpdateTemplate, .discardWorkout].contains($0.op) }
            if draft?.action == .start, !asTemplate, sessionManager.isWorkoutInProgress, !endsSession {
                throw ChatApplyError.outOfDate
            }
        } catch {
            chat.clearPending(note: "Couldn't be applied, because the app's data changed in the meantime.")
            chat.applyError = error.localizedDescription
            return
        }

        let job = ChatApplyJob(
            applier: applier, chat: chat, session: sessionManager, context: modelContext,
            draft: draft, changes: changes, asTemplate: asTemplate)
        if job.changesSession {
            chat.dismiss { job.run() }
        } else if job.run(), !changes.isEmpty, changes.allSatisfy({ sessionManager.activeWorkout != nil && $0.editsLiveWorkout(sessionManager, refs: chat.refs) }), draft == nil {
            // Edits to the workout on screen: get out of the way and show it.
            chat.dismiss(then: {})
        }
    }
}

private extension ChatChange {
    @MainActor
    func editsLiveWorkout(_ session: WorkoutSessionManager, refs: ChatRefTable) -> Bool {
        op == .skipRest || op == .createExercise
            || (workoutId != nil && refs.id(for: workoutId) == session.activeWorkout?.id)
    }
}

/// Applies what's pending. Separate from the view because it may run after the sheet is gone.
@MainActor
private struct ChatApplyJob {
    let applier: ChatChangeApplier
    let chat: WorkoutChatService
    let session: WorkoutSessionManager
    let context: ModelContext
    let draft: WorkoutDraft?
    let changes: [ChatChange]
    let asTemplate: Bool

    var changesSession: Bool {
        changes.contains { $0.op.changesSession } || (draft?.action == .start && !asTemplate)
    }

    @discardableResult
    func run() -> Bool {
        do {
            var done = changes.map(\.summary)
            if !changes.isEmpty {
                try applier.apply(changes)
                chat.markChangesApplied()
            }
            if let draft { done.append(try apply(draft)) }
            chat.clearPending(note: "Applied: " + done.joined(separator: "; "))
            return true
        } catch {
            context.rollback()
            chat.applyError = error.localizedDescription
            chat.isPresented = true
            return false
        }
    }

    private func apply(_ draft: WorkoutDraft) throws -> String {
        if asTemplate || draft.action == .template {
            try WorkoutDraftService.saveTemplate(from: draft, refs: chat.refs, in: context)
            try context.save()
            return "Saved template \(draft.name)"
        }
        if draft.action == .log {
            let workout = try WorkoutDraftService.logWorkout(from: draft, refs: chat.refs, in: context)
            try context.save()
            if let sync = session.syncService {
                Task { await sync.uploadWorkout(workout) }
            }
            return "Logged \(draft.name)"
        }
        try session.startWorkout(from: draft, refs: chat.refs, context: context)
        return "Started \(draft.name)"
    }
}

// MARK: - Changes card

struct ChatChangesCard: View {
    let changes: [ChatChange]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(changes.enumerated()), id: \.offset) { _, change in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: change.permanent ? "exclamationmark.triangle" : "circle.fill")
                        .font(.system(size: change.permanent ? 13 : 5))
                        .foregroundStyle(DesignSystem.Colors.brick2)
                        .frame(width: 16)
                        .accessibilityHidden(true)
                    Text(change.summary)
                        .font(DesignSystem.Typography.sans(14))
                        .foregroundStyle(DesignSystem.Colors.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if changes.contains(where: { $0.permanent && $0.op != .logOut }) {
                Text("This can't be undone.")
                    .font(DesignSystem.Typography.sans(13, weight: .semibold))
                    .foregroundStyle(DesignSystem.Colors.brick2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DesignSystem.Spacing.padCardInner)
        .chatCard(cornerRadius: DesignSystem.CornerRadius.card)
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
    @Environment(WorkoutChatService.self) private var chat
    let title: String

    var body: some View {
        Button { chat.isPresented = true } label: {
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
