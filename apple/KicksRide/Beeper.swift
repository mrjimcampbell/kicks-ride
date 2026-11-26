import AVFoundation

/// Short sine beeps for the workout countdown (3-2-1) and block changes, like the web app.
/// Mixes with music or a video playing on the phone (no ducking: it would last the whole run).
@MainActor
final class Beeper {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private var ready = false

    private func prepare() {
        guard !ready else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        do { try engine.start(); ready = true } catch { ready = false }
    }

    /// One beep: frequency in Hz, duration in seconds.
    func beep(_ hz: Double = 880, _ seconds: Double = 0.12) {
        prepare()
        guard ready, let buf = tone(hz, seconds) else { return }
        player.scheduleBuffer(buf)
        if !player.isPlaying { player.play() }
    }

    func countdown() { beep(880, 0.1) }
    func blockChange() { beep(1320, 0.25) }
    func finished() { beep(660, 0.15); beep(990, 0.3) }

    private func tone(_ hz: Double, _ seconds: Double) -> AVAudioPCMBuffer? {
        let n = AVAudioFrameCount(seconds * format.sampleRate)
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: n), let data = buf.floatChannelData?[0] else { return nil }
        buf.frameLength = n
        for i in 0..<Int(n) {
            let t = Double(i) / format.sampleRate
            // 10 ms attack, exponential-ish decay (no clicks).
            let env = min(1, t / 0.01) * pow(0.001, t / seconds)
            data[i] = Float(sin(2 * .pi * hz * t) * 0.35 * env)
        }
        return buf
    }
}
