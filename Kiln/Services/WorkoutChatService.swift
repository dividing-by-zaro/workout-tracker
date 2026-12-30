import Foundation

struct WorkoutChatMessage: Identifiable, Equatable {
    enum Role: String, Codable {
        case user, assistant
        /// Something that happened in the app, such as changes being applied.
        case event
    }

    let id = UUID()
    let role: Role
    let text: String
}

/// Holds the chat and talks to `POST /api/chat/workout`. The backend is stateless and
/// only proposes: every turn sends the conversation, a snapshot of the app's data and
/// whatever is still waiting to be applied. Lives at app level so the chat survives
/// closing the sheet.
@MainActor
@Observable
final class WorkoutChatService {
    var isPresented = false
    private(set) var messages: [WorkoutChatMessage] = []
    private(set) var draft: WorkoutDraft?
    private(set) var changes: [ChatChange] = []
    private(set) var isSending = false
    private(set) var errorMessage: String?
    /// Shown as an alert when applying failed.
    var applyError: String?

    let refs = ChatRefTable()
    private var requestTask: Task<Void, Never>?
    private var afterDismiss: (() -> Void)?
    private static let maxMessagesSent = 40

    var hasPending: Bool { draft != nil || !changes.isEmpty }

    func send(_ text: String, snapshot: @escaping () -> ChatSnapshot) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSending else { return }
        messages.append(WorkoutChatMessage(role: .user, text: trimmed))
        requestReply(snapshot: snapshot)
    }

    func retry(snapshot: @escaping () -> ChatSnapshot) {
        guard errorMessage != nil, !isSending else { return }
        requestReply(snapshot: snapshot)
    }

    func reset() {
        requestTask?.cancel()
        requestTask = nil
        messages = []
        draft = nil
        changes = []
        isSending = false
        errorMessage = nil
    }

    // MARK: - Pending proposals

    func clearPending(note: String) {
        draft = nil
        changes = []
        messages.append(WorkoutChatMessage(role: .event, text: note))
    }

    func markChangesApplied() {
        changes = []
    }

    // MARK: - Presentation

    /// Closes the sheet and runs `action` once it's gone. Starting or ending a workout
    /// replaces the screen behind it and may present the celebration.
    func dismiss(then action: (() -> Void)? = nil) {
        afterDismiss = action
        isPresented = false
    }

    /// Returns whether something was applied, rather than the sheet just being closed.
    func didDismiss() -> Bool {
        guard let action = afterDismiss else { return false }
        afterDismiss = nil
        action()
        return true
    }

    // MARK: - Request

    private func requestReply(snapshot: @escaping () -> ChatSnapshot) {
        isSending = true
        errorMessage = nil
        requestTask = Task {
            // Reading years of history takes a moment; let the sent message appear first.
            try? await Task.sleep(for: .milliseconds(50))
            guard !Task.isCancelled else { return }
            let body = ChatRequestBody(
                messages: messages.suffix(Self.maxMessagesSent).map { .init(role: $0.role, content: String($0.text.prefix(8000))) },
                snapshot: snapshot(),
                draft: draft,
                changes: changes,
                localTime: Self.localTimestamp()
            )
            do {
                let response = try await Self.post(body)
                guard !Task.isCancelled else { return }
                messages.append(WorkoutChatMessage(role: .assistant, text: response.reply))
                draft = response.draft
                changes = response.changes
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = (error as? ChatError)?.message
                    ?? "Couldn't reach the server. Check your connection."
            }
            isSending = false
        }
    }

    private struct ChatError: Error {
        let message: String
    }

    private static func post(_ body: ChatRequestBody) async throws -> ChatResponseBody {
        let baseURL = Bundle.main.object(forInfoDictionaryKey: "TimerBackendURL") as? String ?? ""
        guard let url = URL(string: baseURL + "/api/chat/workout"),
              let apiKey = KeychainService.load(key: "api-key") else {
            throw ChatError(message: "You're not connected to a Kiln server.")
        }

        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase

        var request = URLRequest(url: url, timeoutInterval: 100)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try encoder.encode(body)

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200, let decoded = try? decoder.decode(ChatResponseBody.self, from: data) else {
            print("WorkoutChat: HTTP \(status)")
            let serverMessage = (try? decoder.decode(ServerError.self, from: data))?.error
            let fallback = status == 404
                ? "This server doesn't have workout chat yet. Update the backend."
                : "Something went wrong (\(status)). Please try again."
            throw ChatError(message: serverMessage ?? fallback)
        }
        return decoded
    }

    private static func localTimestamp() -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = .current
        return f.string(from: .now)
    }
}

// MARK: - Wire format

private struct ChatRequestBody: Encodable {
    struct Message: Encodable {
        let role: WorkoutChatMessage.Role
        let content: String
    }

    let messages: [Message]
    let snapshot: ChatSnapshot
    let draft: WorkoutDraft?
    let changes: [ChatChange]
    let localTime: String
}

private struct ChatResponseBody: Decodable {
    let reply: String
    let draft: WorkoutDraft?
    let changes: [ChatChange]
}

private struct ServerError: Decodable {
    let error: String
}
