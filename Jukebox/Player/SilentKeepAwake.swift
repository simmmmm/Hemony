#if os(iOS)
import AVFoundation

/// Silence on a loop, through the app's own audio session: what keeps
/// Hemony the playing app while its music plays on another device
/// (AudioPlayer.followElsewhere). Zeros, not a quiet volume, so nothing is
/// heard even on the phone's own speaker.
///
/// The system stops the engine for a call, and when the output changes
/// (AirPods connecting may do it): it is started again after both. While
/// another app has the sound it stays off, until that app lets go of it or
/// the music elsewhere is paused and played again.
final class SilentKeepAwake {
    private var engine = AVAudioEngine()
    private var node = AVAudioPlayerNode()
    private var buffer: AVAudioPCMBuffer?
    private var configurationToken: (any NSObjectProtocol)?
    /// Between an interruption's two ends the sound is another's: a change
    /// of output then does not take it back.
    private var isInterrupted = false

    init() { watchConfiguration() }

    var isOn = false {
        didSet {
            guard isOn != oldValue else { return }
            isInterrupted = false
            if isOn { start() } else { stop() }
        }
    }

    func interruptionBegan() { isInterrupted = true }

    func interruptionEnded() {
        isInterrupted = false
        restartIfNeeded()
    }

    /// The media services restarted: an engine made before is dead.
    func rebuild() {
        engine = AVAudioEngine()
        node = AVAudioPlayerNode()
        buffer = nil
        isInterrupted = false
        watchConfiguration()
        if isOn { start() }
    }

    private func restartIfNeeded() {
        guard isOn, !isInterrupted, !engine.isRunning else { return }
        node.stop()
        start()
    }

    private func watchConfiguration() {
        if let configurationToken { NotificationCenter.default.removeObserver(configurationToken) }
        configurationToken = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.restartIfNeeded()
            }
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
