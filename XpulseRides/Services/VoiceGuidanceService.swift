import AVFoundation
import Foundation

/// Speaks turn-by-turn navigation prompts in Spanish using AVSpeechSynthesizer,
/// releasing audio ducking when speech finishes or stops.
@MainActor
final class VoiceGuidanceService: NSObject {
    private let synthesizer = AVSpeechSynthesizer()
    private var lastAnnouncedKey: String?

    var isEnabled: Bool = true

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func announce(stepId: UUID, instruction: String, distanceMeters: Double) {
        guard isEnabled else { return }
        let bucket: String
        if distanceMeters > 450 {
            bucket = "far"
        } else if distanceMeters > 120 {
            bucket = "near"
        } else {
            bucket = "now"
        }

        let key = "\(stepId.uuidString)-\(bucket)"
        guard key != lastAnnouncedKey else { return }
        lastAnnouncedKey = key

        let phrase: String
        switch bucket {
        case "far":
            phrase = "Más adelante, en \(RideFormatters.distance(meters: distanceMeters)), \(instruction)"
        case "near":
            phrase = "En \(RideFormatters.distance(meters: distanceMeters)), \(instruction)"
        default:
            phrase = instruction
        }

        speak(phrase)
    }

    func speak(_ text: String) {
        guard isEnabled else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        try? session.setActive(true)

        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.voice = AVSpeechSynthesisVoice(language: "es-CO")
            ?? AVSpeechSynthesisVoice(language: "es-MX")
            ?? AVSpeechSynthesisVoice(language: "es-ES")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.96
        utterance.volume = 1.0

        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        synthesizer.speak(utterance)
    }

    func reset() {
        lastAnnouncedKey = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

extension VoiceGuidanceService: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
