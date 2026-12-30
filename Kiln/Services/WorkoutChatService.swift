import Foundation
import SwiftData

struct WorkoutChatMessage: Identifiable, Equatable {
    enum Role: String, Codable {
        case user, assistant
    }

    let id = UUID()
    let role: Role
    let text: String
}

/// Holds the workout chat and talks to `POST /api/chat/workout`. The backend is
/// stateless: every turn sends the conversation, the current draft and a snapshot
/// of the exercise library. Lives at app level so closing the sheet keeps the chat.
@MainActor
@Observable
final class WorkoutChatService {
    private(set) var messages: [WorkoutChatMessage] = []
    private(set) var draft: WorkoutDraft?
    private(set) var isSending = false
    private(set) var errorMessage: String?
    /// Set once the current draft has been saved as a template, so a workout
    /// started from it is linked to that template.
    var savedTemplateId: UUID?

    private var requestTask: Task<Void, Never>?
    private static let maxMessagesSent = 40

    func send(_ text: String, activeWorkout: Workout?, context: ModelContext) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSending else { return }
        messages.append(WorkoutChatMessage(role: .user, text: trimmed))
        requestReply(activeWorkout: activeWorkout, context: context)
    }

    func retry(activeWorkout: Workout?, context: ModelContext) {
        guard messages.last?.role == .user, !isSending else { return }
        requestReply(activeWorkout: activeWorkout, context: context)
    }

    func reset() {
        requestTask?.cancel()
        requestTask = nil
        messages = []
        draft = nil
        isSending = false
        errorMessage = nil
        savedTemplateId = nil
    }

    // MARK: - Request

    private func requestReply(activeWorkout: Workout?, context: ModelContext) {
        isSending = true
        errorMessage = nil
        let body = makeRequestBody(activeWorkout: activeWorkout, context: context)

        requestTask = Task {
            do {
                let response = try await Self.post(body)
                guard !Task.isCancelled else { return }
                messages.append(WorkoutChatMessage(role: .assistant, text: response.reply))
                if response.draft != draft {
                    draft = response.draft
                    savedTemplateId = nil
                }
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

    // MARK: - Snapshot

    private func makeRequestBody(activeWorkout: Workout?, context: ModelContext) -> ChatRequestBody {
        let exercises = (try? context.fetch(FetchDescriptor<Exercise>(sortBy: [SortDescriptor(\.name)]))) ?? []
        let templates = (try? context.fetch(FetchDescriptor<WorkoutTemplate>(sortBy: [SortDescriptor(\.name)]))) ?? []
        let workouts = WorkoutHistoryService.fetchCompletedWorkouts(context: context) ?? []

        // Workouts are newest first, so the first completed entry wins.
        var lastSessions: [UUID: (date: Date, sets: [WorkoutSet])] = [:]
        for workout in workouts {
            for entry in workout.exercises {
                guard let id = entry.exercise?.id, lastSessions[id] == nil else { continue }
                let sets = entry.sortedSets.filter(\.isCompleted)
                if !sets.isEmpty { lastSessions[id] = (workout.startedAt, sets) }
            }
        }

        return ChatRequestBody(
            messages: messages.suffix(Self.maxMessagesSent).map { .init(role: $0.role, content: $0.text) },
            exercises: exercises.map { exercise in
                let last = lastSessions[exercise.id]
                return .init(
                    id: exercise.id.uuidString,
                    name: exercise.name,
                    equipmentType: exercise.resolvedEquipmentType,
                    bodyPart: exercise.resolvedBodyPart,
                    lastPerformed: last.map { Self.dayFormatter.string(from: $0.date) },
                    lastSets: last?.sets.map {
                        PlannedSet(weight: $0.weight, reps: $0.reps, distance: $0.distance, seconds: $0.seconds, rpe: $0.rpe)
                    } ?? []
                )
            },
            templates: templates.map { template in
                .init(
                    id: template.id.uuidString,
                    name: template.name,
                    exercises: template.sortedExercises.compactMap { item in
                        item.exercise.map { .init(exerciseId: $0.id.uuidString, sets: item.defaultSets) }
                    }
                )
            },
            draft: draft,
            activeWorkout: activeWorkout.map { workout in
                .init(name: workout.name, exercises: workout.sortedExercises.compactMap { $0.exercise?.name })
            },
            localTime: Self.localTimestamp()
        )
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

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

    struct LibraryExercise: Encodable {
        let id: String
        let name: String
        let equipmentType: EquipmentType
        let bodyPart: BodyPart
        let lastPerformed: String?
        let lastSets: [PlannedSet]
    }

    struct Template: Encodable {
        struct Item: Encodable {
            let exerciseId: String
            let sets: Int
        }

        let id: String
        let name: String
        let exercises: [Item]
    }

    struct ActiveWorkout: Encodable {
        let name: String
        let exercises: [String]
    }

    let messages: [Message]
    let exercises: [LibraryExercise]
    let templates: [Template]
    let draft: WorkoutDraft?
    let activeWorkout: ActiveWorkout?
    let localTime: String
}

private struct ChatResponseBody: Decodable {
    let reply: String
    let draft: WorkoutDraft?
}

private struct ServerError: Decodable {
    let error: String
}
