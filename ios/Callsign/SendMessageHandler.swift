import Intents

/// Siri's "Reply: yes, upload it" after an announcement, or "Send a message to Coffee reel render with Callsign".
/// The recipient is a task; its handle is the session id the notification carried.
final class SendMessageHandler: NSObject, INSendMessageIntentHandling {
    func resolveRecipients(for intent: INSendMessageIntent) async -> [INSendMessageRecipientResolutionResult] {
        guard let recipients = intent.recipients, !recipients.isEmpty else {
            // A reply to an announced notification may carry only the conversation.
            if intent.conversationIdentifier != nil { return [] }
            return [.needsValue()]
        }
        var results: [INSendMessageRecipientResolutionResult] = []
        let live = (try? await Daemon.shared.sessions()) ?? []
        for person in recipients {
            if let handle = person.personHandle?.value, live.contains(where: { $0.id == handle }) || handle == intent.conversationIdentifier {
                results.append(.success(with: person))
                continue
            }
            // Spoken by name: match the task names.
            let spoken = person.displayName.lowercased()
            let matches = live.filter { $0.task.lowercased().contains(spoken) || spoken.contains($0.task.lowercased()) }
            switch matches.count {
            case 1:
                results.append(.success(with: Self.person(for: matches[0])))
            case 0:
                results.append(.unsupported())
            default:
                results.append(.disambiguation(with: matches.map(Self.person(for:))))
            }
        }
        return results
    }

    func resolveContent(for intent: INSendMessageIntent) async -> INStringResolutionResult {
        if let text = intent.content, !text.trimmingCharacters(in: .whitespaces).isEmpty { return .success(with: text) }
        return .needsValue()
    }

    func handle(intent: INSendMessageIntent) async -> INSendMessageIntentResponse {
        guard let text = intent.content,
              let sessionId = intent.recipients?.first?.personHandle?.value ?? intent.conversationIdentifier
        else { return INSendMessageIntentResponse(code: .failure, userActivity: nil) }
        do {
            _ = try await Daemon.shared.reply(sessionId: sessionId, text: text)
            return INSendMessageIntentResponse(code: .success, userActivity: nil)
        } catch DaemonError.unreachable {
            return INSendMessageIntentResponse(code: .failureMessageServiceNotAvailable, userActivity: nil)
        } catch {
            return INSendMessageIntentResponse(code: .failure, userActivity: nil)
        }
    }

    static func person(for session: TaskSession) -> INPerson {
        INPerson(
            personHandle: INPersonHandle(value: session.id, type: .unknown),
            nameComponents: nil, displayName: session.task, image: nil,
            contactIdentifier: nil, customIdentifier: session.id
        )
    }
}
