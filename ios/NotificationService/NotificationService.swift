import Intents
import UserNotifications

/// Turns each push into a communication notification whose sender is the task ("Coffee reel render"), so that
/// Announce Notifications reads it through the AirPods and Siri's "Reply" goes back to that task.
final class NotificationService: UNNotificationServiceExtension {
    private var contentHandler: ((UNNotificationContent) -> Void)?
    private var bestAttempt: UNMutableNotificationContent?

    override func didReceive(
        _ request: UNNotificationRequest,
        withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
    ) {
        self.contentHandler = contentHandler
        let content = (request.content.mutableCopy() as? UNMutableNotificationContent) ?? UNMutableNotificationContent()
        bestAttempt = content

        let info = request.content.userInfo["callsign"] as? [String: Any] ?? [:]
        let sessionId = info["sessionId"] as? String
        let task = (info["task"] as? String) ?? content.title

        // The task speaks as a person: its handle is the session id, which is how a reply finds its way back.
        let sender = INPerson(
            personHandle: INPersonHandle(value: sessionId ?? "callsign", type: .unknown),
            nameComponents: nil,
            displayName: task,
            image: nil,
            contactIdentifier: nil,
            customIdentifier: sessionId ?? "callsign",
            isMe: false,
            suggestionType: .none
        )
        let intent = INSendMessageIntent(
            recipients: nil,
            outgoingMessageType: .outgoingMessageText,
            content: content.body,
            speakableGroupName: nil,
            conversationIdentifier: sessionId ?? "callsign",
            serviceName: nil,
            sender: sender,
            attachments: nil
        )
        let interaction = INInteraction(intent: intent, response: nil)
        interaction.direction = .incoming
        interaction.donate { _ in
            do {
                let updated = try content.updating(from: intent)
                contentHandler(updated)
            } catch {
                contentHandler(content)
            }
        }
    }

    override func serviceExtensionTimeWillExpire() {
        if let contentHandler, let bestAttempt { contentHandler(bestAttempt) }
    }
}
