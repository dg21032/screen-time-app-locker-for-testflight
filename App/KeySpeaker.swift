import AVFoundation
import VaultCore

struct CodePart: Hashable {
    let code: String
    let intro: String
}

/// Reads the scrambled keys aloud, so they can be typed while another app is on screen.
@MainActor
final class KeySpeaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var speaking = false
    @Published private(set) var finished = false
    private let synthesizer = AVSpeechSynthesizer()
    private var silence: AVAudioPlayer?
    private var last: AVSpeechUtterance?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func start(_ parts: [CodePart], pause: Double) throws {
        stop()
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try session.setActive(true)
        // iOS may suspend the app in the gaps between words unless audio keeps playing.
        silence = try AVAudioPlayer(data: Self.silentWAV)
        silence?.numberOfLoops = -1
        silence?.play()

        finished = false
        speaking = true
        say("Go to the passcode screen now. Starting in ten seconds.", then: 10)
        for part in parts {
            say(part.intro, then: 2)
            for key in Scrambler.keys(for: part.code) {
                switch key {
                case .digit(let d): say(String(d), then: pause)
                case .delete: say("delete", then: pause)
                }
            }
            say("Done.", then: 3)
        }
        say("That's all the keys. Go back to the vault.", then: 0)
    }

    func stop() {
        last = nil
        synthesizer.stopSpeaking(at: .immediate)
        finish(completed: false)
    }

    private func say(_ text: String, then delay: TimeInterval) {
        let u = AVSpeechUtterance(string: text)
        u.postUtteranceDelay = delay
        last = u
        synthesizer.speak(u)
    }

    private func finish(completed: Bool) {
        silence?.stop()
        silence = nil
        speaking = false
        if completed { finished = true }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in
            if let last = self.last, ObjectIdentifier(last) == id { self.finish(completed: true) }
        }
    }

    /// One second of 8 kHz, 8-bit mono silence.
    private static let silentWAV: Data = {
        func le<T: FixedWidthInteger>(_ v: T) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
        let n: UInt32 = 8000
        var d = Data("RIFF".utf8) + le(36 + n) + Data("WAVEfmt ".utf8)
        d += le(UInt32(16)) + le(UInt16(1)) + le(UInt16(1))
        d += le(n) + le(n) + le(UInt16(1)) + le(UInt16(8))
        d += Data("data".utf8) + le(n) + Data(repeating: 128, count: Int(n))
        return d
    }()
}
