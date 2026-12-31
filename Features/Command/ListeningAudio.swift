import AVFAudio

/// The audio session while the app listens. His music plays on where it was playing: the phone's own microphone
/// listens,
/// so headphones are never switched to call quality, and they are never swapped for the phone's speaker.
enum ListeningAudio {
    /// Ports that are the phone itself: only there does the music reach the microphone, and only there does listening
    /// need the speaker asked for (the play-and-record category would use the earpiece).
    private static let phone: Set<AVAudioSession.Port> = [.builtInSpeaker, .builtInReceiver]

    /// The options for where sound is going now. Music in headphones, a car or a room speaker keeps its volume; on the
    /// phone's own speaker it is lowered, so his words are heard over it.
    static func options(playingThrough outputs: [AVAudioSession.Port]) -> AVAudioSession.CategoryOptions {
        let elsewhere: AVAudioSession.CategoryOptions = [.allowBluetoothA2DP, .allowAirPlay]
        return outputs.allSatisfy(phone.contains)
            ? elsewhere.union([.duckOthers, .defaultToSpeaker])
            : elsewhere.union(.mixWithOthers)
    }

    static func begin() throws -> AVAudioSession {
        let session = AVAudioSession.sharedInstance()
        let outputs = session.currentRoute.outputs.map(\.portType)
        // Lowering the music needs playAndRecord (QA S1: with .record it throws, and every listen read as "busy").
        try session.setCategory(.playAndRecord, mode: .measurement, options: options(playingThrough: outputs))
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        return session
    }
}
