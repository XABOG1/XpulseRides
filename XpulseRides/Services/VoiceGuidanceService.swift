import AVFoundation
import Foundation

/// Speaks turn-by-turn navigation prompts in Spanish using AVSpeechSynthesizer.
@MainActor
final class VoiceGuidanceService {
    private let synthesizer = AVSpeechSynthesizer()
    private var lastAnnouncedKey: String?

    var isEnabled: Bool = true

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
            phrase = "En \(RideFormatters.distance(meters: distanceMeters)), \(instruction)"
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
    }
}
