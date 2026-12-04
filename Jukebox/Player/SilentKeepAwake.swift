#if os(iOS)
import AVFoundation

/// Silence on a loop, through the app's own audio session: what keeps
/// Jukebox the playing app while its music plays on another device
/// (AudioPlayer.followElsewhere). Zeros, not a quiet volume, so nothing is
/// heard even on the phone's own speaker.
final class SilentKeepAwake {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private var buffer: AVAudioPCMBuffer?

    var isOn = false {
        didSet {
            guard isOn != oldValue else { return }
            if isOn { start() } else { stop() }
        }
    }

    private func start() {
        if buffer == nil {
            // One second, at a fixed format: the mixer's own may have no
            // channels while the session is inactive.
            guard let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2),
                  let made = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100) else { return }
            made.frameLength = made.frameCapacity
            if let channels = made.floatChannelData {
                for channel in 0..<Int(format.channelCount) {
                    channels[channel].update(repeating: 0, count: Int(made.frameLength))
                }
            }
            buffer = made
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
        }
        guard let buffer else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        engine.prepare()
        guard (try? engine.start()) != nil else { return }
        node.scheduleBuffer(buffer, at: nil, options: .loops)
        node.play()
    }

    private func stop() {
        node.stop()
        engine.stop()
    }
}
#endif
