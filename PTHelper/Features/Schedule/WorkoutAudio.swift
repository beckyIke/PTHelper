import AVFoundation
import Observation

@MainActor @Observable
final class WorkoutAudio: NSObject, AVSpeechSynthesizerDelegate {
    private let speech = AVSpeechSynthesizer()
    private var tone: AVAudioPlayer?
    private(set) var isSpeaking = false
    private(set) var message: String?

    override init() {
        super.init()
        speech.delegate = self
        tone = try? AVAudioPlayer(data: Self.countdownWave())
        tone?.volume = 0.4
        tone?.prepareToPlay()
    }

    func read(_ text: String) {
        stop()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
            let utterance = AVSpeechUtterance(string: text)
            utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.9
            isSpeaking = true
            message = nil
            speech.speak(utterance)
        } catch {
            message = "Audio is unavailable. You can still read the instructions and continue."
            isSpeaking = false
        }
    }

    func chime() {
        guard !isSpeaking else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            tone?.currentTime = 0
            tone?.play()
        } catch {
            message = "Countdown audio is unavailable. The visual countdown will continue."
        }
    }

    func stop() {
        speech.stopSpeaking(at: .immediate)
        tone?.stop()
        isSpeaking = false
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                      didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self, !self.speech.isSpeaking else { return }
            self.isSpeaking = false
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        }
    }

    /// Short, generated PCM tone, so countdown sounds don't depend on downloaded assets or system IDs.
    private static func countdownWave() -> Data {
        let rate = 22_050
        let samples = rate / 6
        var data = Data()
        func string(_ value: String) { data.append(contentsOf: value.utf8) }
        func word<T: FixedWidthInteger>(_ value: T) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        string("RIFF"); word(UInt32(36 + samples * 2)); string("WAVEfmt ")
        word(UInt32(16)); word(UInt16(1)); word(UInt16(1)); word(UInt32(rate))
        word(UInt32(rate * 2)); word(UInt16(2)); word(UInt16(16))
        string("data"); word(UInt32(samples * 2))
        for index in 0..<samples {
            let envelope = sin(Double(index) / Double(samples) * .pi)
            let wave = sin(2 * .pi * 660 * Double(index) / Double(rate))
            word(Int16(wave * envelope * 12_000))
        }
        return data
    }
}
