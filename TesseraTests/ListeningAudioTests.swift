import AVFAudio
@testable import Tessera
import Testing

/// His music while the app listens: it stays in his headphones at its volume, and on the phone it stays on the speaker.
struct ListeningAudioTests {
    @Test(arguments: [AVAudioSession.Port.bluetoothA2DP, .headphones, .airPlay, .carAudio, .usbAudio])
    func musicElsewhereIsLeftAlone(port: AVAudioSession.Port) {
        let options = ListeningAudio.options(playingThrough: [port])
        #expect(options.isSuperset(of: [.allowBluetoothA2DP, .allowAirPlay, .mixWithOthers]))
        #expect(options.isDisjoint(with: [.duckOthers, .defaultToSpeaker]))
    }

    @Test(arguments: [[AVAudioSession.Port.builtInSpeaker], [.builtInReceiver], []])
    func thePhonesSpeakerStaysTheSpeaker(ports: [AVAudioSession.Port]) {
        let options = ListeningAudio.options(playingThrough: ports)
        #expect(options.isSuperset(of: [.duckOthers, .defaultToSpeaker]))
    }

    /// The call profile would turn his music down to phone-call sound.
    @Test func headphonesNeverSwitchToCallQuality() {
        for ports in [[AVAudioSession.Port.bluetoothA2DP], [.bluetoothHFP], [.builtInSpeaker]] {
            #expect(!ListeningAudio.options(playingThrough: ports).contains(.allowBluetoothHFP))
        }
    }

    @Test func thePhoneTakesBothSetsOfOptions() throws {
        let session = AVAudioSession.sharedInstance()
        defer { try? session.setCategory(.soloAmbient) }
        for ports in [[AVAudioSession.Port.bluetoothA2DP], [.builtInSpeaker]] {
            try session.setCategory(.playAndRecord, mode: .measurement,
                                    options: ListeningAudio.options(playingThrough: ports))
        }
    }
}
