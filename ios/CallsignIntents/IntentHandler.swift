import Intents

/// Siri's spoken replies ("Reply: yes, upload it" after an announcement). An Intents extension, unlike the app, runs
/// while the phone is locked, which is how replies from the AirPods get through.
final class IntentHandler: INExtension {
    override func handler(for intent: INIntent) -> Any {
        siriLog.notice("extension handler for \(String(describing: type(of: intent)), privacy: .public)")
        return SendMessageHandler()
    }
}
