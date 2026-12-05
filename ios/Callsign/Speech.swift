import AVFoundation
import NaturalLanguage
import Speech
import SwiftUI

/// Speech to text in the app (not Siri): the iPhone's own recognizer, on-device when it can, in the language the user
/// picks (Korean by default). It hears Korean, and it shows what it heard while you speak.
@MainActor @Observable
final class SpeechInput {
    var transcript = ""
    var level: Double = 0
    var isRunning = false
    var problem: String?

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    func start(languageCode: String) async {
        problem = nil
        transcript = ""
        guard await Self.authorize() else {
            problem = "마이크와 음성 인식을 허용해 주세요 (설정 → 앱 → Callsign)."
            return
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: languageCode)), recognizer.isAvailable else {
            problem = "이 언어의 음성 인식을 지금 쓸 수 없어요."
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker, .allowBluetoothHFP])
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.addsPunctuation = true
            if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
            self.request = request

            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                request.append(buffer)
                let level = Self.rms(buffer)
                Task { @MainActor in self?.level = level }
            }
            engine.prepare()
            try engine.start()
            isRunning = true

            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                Task { @MainActor in
                    guard let self else { return }
                    if let result { self.transcript = result.bestTranscription.formattedString }
                    if error != nil, self.isRunning, self.transcript.isEmpty { self.problem = "잘 못 들었어요. 다시 말해 주세요." }
                }
            }
        } catch {
            problem = "녹음을 시작하지 못했어요: \(error.localizedDescription)"
            teardown()
        }
    }

    /// Stops listening and returns what was heard.
    @discardableResult
    func stop() async -> String {
        guard isRunning else { return transcript }
        request?.endAudio()
        // Give the recognizer a moment to settle the last words.
        try? await Task.sleep(for: .milliseconds(350))
        teardown()
        return transcript.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func cancel() {
        task?.cancel()
        teardown()
        transcript = ""
    }

    private func teardown() {
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        task = nil
        request = nil
        isRunning = false
        level = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private static func authorize() async -> Bool {
        let speech = await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
        }
        let mic = await AVAudioApplication.requestRecordPermission()
        return speech && mic
    }

    nonisolated private static func rms(_ buffer: AVAudioPCMBuffer) -> Double {
        guard let data = buffer.floatChannelData?[0] else { return 0 }
        let n = Int(buffer.frameLength)
        guard n > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<n { sum += data[i] * data[i] }
        let rms = sqrt(sum / Float(n))
        return min(1, Double(rms) * 12)
    }
}

/// Reads a result aloud in the app, in the language the text is written in.
@MainActor @Observable
final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    var isSpeaking = false
    var isPaused = false
    private let synth = AVSpeechSynthesizer()
    private var onFinish: (() -> Void)?

    override init() {
        super.init()
        synth.delegate = self
    }

    func speak(_ text: String, onFinish: (() -> Void)? = nil) {
        stop()
        self.onFinish = onFinish
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        let u = AVSpeechUtterance(string: text)
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        u.voice = AVSpeechSynthesisVoice(language: recognizer.dominantLanguage == .korean ? "ko-KR" : "en-US")
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 1.05
        isSpeaking = true
        isPaused = false
        synth.speak(u)
    }

    func togglePause() {
        if synth.isPaused { synth.continueSpeaking(); isPaused = false } else { synth.pauseSpeaking(at: .word); isPaused = true }
    }

    func stop() {
        onFinish = nil
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        isSpeaking = false
        isPaused = false
    }

    nonisolated func speechSynthesizer(_: AVSpeechSynthesizer, didFinish _: AVSpeechUtterance) {
        Task { @MainActor in
            self.isSpeaking = false
            self.isPaused = false
            let done = self.onFinish
            self.onFinish = nil
            done?()
        }
    }
}
