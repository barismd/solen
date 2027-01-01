import AVFoundation
import UIKit

/// iOS stops an app a few seconds after it left the screen, unless it plays sound. While something is downloaded or an extension
/// works that the user allowed it, Solen therefore plays silence, which leaves the music of other apps alone.
final class BackgroundWork {
    var downloads = false { didSet { if downloads != oldValue { update() } } }
    var extensionWorks: () -> Bool = { false }
    var soundPlays: () -> Bool = { false }
    private var player: AVAudioPlayer?
    private var again: Timer?
    private var grace = UIBackgroundTaskIdentifier.invalid

    init() {
        let center = NotificationCenter.default
        for name in [UIApplication.didEnterBackgroundNotification, UIApplication.willEnterForegroundNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.update() }
        }
        // A call or another app may have ended the sound.
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            guard note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.ended.rawValue else { return }
            self?.player = nil
            self?.update()
        }
    }

    private func update() {
        guard UIApplication.shared.applicationState == .background, downloads || extensionWorks() else { return stop() }
        // Extensions do not tell when they are done.
        if again == nil { again = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.update() } }
        guard player == nil else { return }
        if grace == .invalid { grace = UIApplication.shared.beginBackgroundTask { [weak self] in self?.endGrace() } }
        let session = AVAudioSession.sharedInstance()
        // A page that plays sound has set up the session as it needs it.
        if !soundPlays() { try? session.setCategory(.playback, options: .mixWithOthers) }
        try? session.setActive(true)
        player = try? AVAudioPlayer(data: Self.silence)
        player?.numberOfLoops = -1
        player?.play()
    }

    private func stop() {
        again?.invalidate()
        again = nil
        endGrace()
        guard player != nil else { return }
        player?.stop()
        player = nil
    }

    private func endGrace() {
        guard grace != .invalid else { return }
        UIApplication.shared.endBackgroundTask(grace)
        grace = .invalid
    }

    /// One second as a WAV file: 8000 samples of 16 bits.
    private static let silence: Data = {
        let size: UInt32 = 16000
        var file = Data()
        func add<Number: FixedWidthInteger>(_ number: Number) { withUnsafeBytes(of: number.littleEndian) { file.append(contentsOf: $0) } }
        file.append(Data("RIFF".utf8)); add(36 + size); file.append(Data("WAVEfmt ".utf8)); add(UInt32(16))
        for number: UInt16 in [1, 1] { add(number) }
        add(UInt32(8000)); add(size); add(UInt16(2)); add(UInt16(16))
        file.append(Data("data".utf8)); add(size); file.append(Data(count: Int(size)))
        return file
    }()
}
