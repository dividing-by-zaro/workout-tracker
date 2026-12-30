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

    /// Messages in a row from the same side, so the theme can join them.
    private var messageGroups: [[WorkoutChatMessage]] {
        chat.messages.reduce(into: []) { groups, message in
            if groups.last?.last?.role == message.role {
                groups[groups.count - 1].append(message)
            } else {
                groups.append([message])
            }
        }
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                let width = geometry.size.width - DesignSystem.Spacing.page * 2
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            if chat.messages.isEmpty {
                                emptyState(width: width)
                                    .frame(minHeight: geometry.size.height - 70, alignment: .top)
                            }
                            ForEach(messageGroups, id: \.first?.id) { group in
                                messages(group)
                            }
                            if chat.isSending {
                                HStack(spacing: DesignSystem.Spacing.sm) {
                                    ProgressView()
                                    Text("Working on it…")
                                        .font(DesignSystem.Typography.body)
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
                                WorkoutDraftCard(draft: draft, width: width)
                            }
                            if chat.hasPending, !chat.isSending {
                                actions
                            }
                            Color.clear.frame(height: 1).id(Self.bottomID)
                        }
                        .padding(DesignSystem.Spacing.page)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onAppear { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
                    .onChange(of: chat.messages) { scrollToBottom(proxy) }
                    .onChange(of: chat.isSending) { scrollToBottom(proxy) }
                }
            }
            .safeAreaInset(edge: .bottom) { inputBar }
            .screenBackground()
            .navigationTitle("Chat")
            .navigationBarTitleDisplayMode(.inline)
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
                            .foregroundStyle(DesignSystem.Colors.accent)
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
                // Mid-workout it's for something quick. Otherwise let the user read what it does.
                if chat.messages.isEmpty, sessionManager.isWorkoutInProgress { isInputFocused = true }
            }
        }
    }

    // MARK: - Conversation

    private func emptyState(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            ThemeStore.shared.theme.wordmark("What's the plan?", width: width - 4, lineLimit: 3)
                .padding(.top, isInputFocused ? 0 : 40)
            if !isInputFocused { Spacer(minLength: 0) }
            Text("Start, log or change anything. Nothing happens until you tap to apply it.")
                .font(DesignSystem.Typography.sans(19, weight: .semibold))
                .foregroundStyle(DesignSystem.Colors.ink2)
                .padding(.horizontal, 4)
        }
    }

    @ViewBuilder
    private func messages(_ group: [WorkoutChatMessage]) -> some View {
        switch group.first?.role {
        case .user:
            ThemeStore.shared.theme.chatBubbles(group.map(\.text))
        case .event:
            ForEach(group) { message in
                Text(message.text)
                    .font(DesignSystem.Typography.caption)
                    .foregroundStyle(DesignSystem.Colors.ink3)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        default:
            ForEach(group) { message in
                Text(message.text)
                    .font(DesignSystem.Typography.sans(19, weight: .semibold))
                    .tracking(-0.4)
                    .foregroundStyle(DesignSystem.Colors.ink)
                    .textSelection(.enabled)
                    .padding(.horizontal, 4)
            }
        }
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
            .foregroundStyle(DesignSystem.Colors.accent)
        }
        .padding(.horizontal, 4)
    }

    private var inputBar: some View {
        ThemeStore.shared.theme.chatInput(ChatInputModel(
            text: $input,
            focus: $isInputFocused,
            prompt: chat.hasPending ? "Change something" : "What do you want to do?",
            isSecondary: chat.hasPending,
            canSend: canSend,
            send: send
        ))
        .padding(.horizontal, DesignSystem.Spacing.page)
        .padding(.vertical, 10)
        .background(DesignSystem.Colors.background)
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
            Button(applyTitle) { apply(asTemplate: false) }
                .buttonStyle(.primary)
            HStack(spacing: 0) {
                if let draft = chat.draft, draft.action != .template, chat.changes.isEmpty {
                    secondaryButton("Save as template", color: DesignSystem.Colors.ink) { apply(asTemplate: true) }
                }
                secondaryButton("Cancel", color: DesignSystem.Colors.ink3) {
                    chat.clearPending(note: "Cancelled. Nothing was changed.")
                }
            }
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

    private func secondaryButton(_ title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(DesignSystem.Typography.sans(17, weight: .bold))
                .foregroundStyle(color)
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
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
                        .foregroundStyle(change.permanent ? DesignSystem.Colors.danger : DesignSystem.Colors.accent)
                        .frame(width: 16)
                        .accessibilityHidden(true)
                    Text(change.summary)
                        .font(DesignSystem.Typography.sans(20, weight: .bold))
                        .tracking(-0.6)
                        .foregroundStyle(DesignSystem.Colors.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if changes.contains(where: { $0.permanent && $0.op != .logOut }) {
                Text("This can't be undone.")
                    .font(DesignSystem.Typography.sans(15, weight: .semibold))
                    .foregroundStyle(DesignSystem.Colors.danger)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }
}

// MARK: - Draft card

struct WorkoutDraftCard: View {
    let draft: WorkoutDraft
    let width: CGFloat

    private var subtitle: String {
        let sets = draft.exercises.reduce(0) { $0 + $1.sets.count }
        var parts = ["\(draft.exercises.count) exercise\(draft.exercises.count == 1 ? "" : "s")"]
        if sets > 0 { parts.append("\(sets) set\(sets == 1 ? "" : "s")") }
        if let date = draft.performedDate {
            parts.append(date.formatted(.dateTime.weekday().month().day().hour().minute()))
        }
        if let minutes = draft.durationMinutes { parts.append("\(minutes) min") }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 12) {
                ThemeStore.shared.theme.wordmark(draft.name, width: width - 30, lineLimit: 2)
                Text(subtitle)
                    .font(DesignSystem.Typography.bodyBold)
                    .foregroundStyle(DesignSystem.Colors.ink3)
                    .padding(.horizontal, 4)
                if let notes = draft.notes, !notes.isEmpty {
                    Text(notes)
                        .font(DesignSystem.Typography.body)
                        .foregroundStyle(DesignSystem.Colors.ink2)
                        .padding(.horizontal, 4)
                }
            }
            ForEach(Array(draft.exercises.enumerated()), id: \.offset) { _, exercise in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(exercise.name)
                            .font(DesignSystem.Typography.sans(20, weight: .bold))
                            .tracking(-0.6)
                            .foregroundStyle(DesignSystem.Colors.ink)
                        Text(exercise.isNew ? "New, \(exercise.equipmentType.displayName)" : exercise.equipmentType.displayName)
                            .font(DesignSystem.Typography.caption)
                            .foregroundStyle(DesignSystem.Colors.ink3)
                    }
                    .padding(.horizontal, 4)
                    if exercise.sets.contains(where: { $0 != PlannedSet() }) {
                        ThemeStore.shared.theme.setChain(Array(exercise.sets, type: exercise.equipmentType), width: width)
                    } else if !exercise.sets.isEmpty {
                        Text("\(exercise.sets.count) set\(exercise.sets.count == 1 ? "" : "s"), fill in as you go")
                            .font(DesignSystem.Typography.body)
                            .foregroundStyle(DesignSystem.Colors.ink2)
                            .padding(.horizontal, 4)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
                    .foregroundStyle(DesignSystem.Colors.accent)
                Text(title)
                    .font(DesignSystem.Typography.body)
                    .foregroundStyle(DesignSystem.Colors.ink2)
                Spacer()
            }
            .padding(.horizontal, 20)
            .frame(height: 50)
            .card(cornerRadius: DesignSystem.CornerRadius.button)
        }
        .buttonStyle(.plain)
    }
}
