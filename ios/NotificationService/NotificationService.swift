import Intents
import UIKit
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
        let avatar = Self.avatar()
        let sender = INPerson(
            personHandle: INPersonHandle(value: sessionId ?? "callsign", type: .unknown),
            nameComponents: nil,
            displayName: task,
            image: avatar,
            contactIdentifier: nil,
            customIdentifier: sessionId ?? "callsign",
            isMe: false,
            suggestionType: .none
        )
        // The listener is the one recipient. Without a recipient iOS refuses to donate the message ("no valid parameter
        // combinations"), and an undonated message isn't one Siri announces or replies to.
        let me = INPerson(
            personHandle: INPersonHandle(value: "callsign-me", type: .unknown),
            nameComponents: nil,
            displayName: nil,
            image: nil,
            contactIdentifier: nil,
            customIdentifier: "callsign-me",
            isMe: true,
            suggestionType: .none
        )
        let intent = INSendMessageIntent(
            recipients: [me],
            outgoingMessageType: .outgoingMessageText,
            content: content.body,
            speakableGroupName: nil,
            conversationIdentifier: sessionId ?? "callsign",
            serviceName: nil,
            sender: sender,
            attachments: nil
        )
        if let avatar { intent.setImage(avatar, forParameterNamed: \.sender) }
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

    /// A round radio-waves avatar, so the notification shows as a message from the task rather than an app alert.
    private static func avatar() -> INImage? {
        let size = CGSize(width: 120, height: 120)
        let png = UIGraphicsImageRenderer(size: size).pngData { ctx in
            UIColor.systemOrange.setFill()
            ctx.cgContext.fillEllipse(in: CGRect(origin: .zero, size: size))
            let config = UIImage.SymbolConfiguration(pointSize: 56, weight: .semibold)
            if let symbol = UIImage(systemName: "dot.radiowaves.left.and.right", withConfiguration: config)?
                .withTintColor(.white, renderingMode: .alwaysOriginal) {
                let s = symbol.size
                symbol.draw(at: CGPoint(x: (size.width - s.width) / 2, y: (size.height - s.height) / 2))
            }
        }
        return INImage(imageData: png)
    }

    override func serviceExtensionTimeWillExpire() {
        if let contentHandler, let bestAttempt { contentHandler(bestAttempt) }
    }
}
