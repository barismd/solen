import AVFoundation

/// chrome.tts: reads texts of extensions aloud, one after the other.
final class Speech: NSObject, AVSpeechSynthesizerDelegate {
    private struct Job { let number: Int?, id: String, length: Int }
    private lazy var voice: AVSpeechSynthesizer = {
        let voice = AVSpeechSynthesizer()
        voice.delegate = self
        return voice
    }()
    private var jobs: [ObjectIdentifier: Job] = [:]
    /// The extension and its event.
    var onEvent: (String, JSON) -> Void = { _, _ in }

    static let voices: [JSON] = AVSpeechSynthesisVoice.speechVoices().map {
        ["voiceName": $0.name, "lang": $0.language, "remote": false, "eventTypes": ["start", "end", "word", "interrupted", "cancelled", "pause", "resume"]]
    }

    func call(_ call: Call) {
        switch call.name {
        case "speak":
            let wanted = call.object(1), text = call.text(0) ?? ""
            guard text.count <= 32768 else { return call.fail("Utterance length is too long.") }
            let words = AVSpeechUtterance(string: text)
            words.rate = min(max(Float(wanted["rate"] as? Double ?? 1) * AVSpeechUtteranceDefaultSpeechRate, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
            words.pitchMultiplier = min(max(Float(wanted["pitch"] as? Double ?? 1), 0.5), 2)
            words.volume = min(max(Float(wanted["volume"] as? Double ?? 1), 0), 1)
            let name = wanted["voiceName"] as? String
            words.voice = name.flatMap { name in AVSpeechSynthesisVoice.speechVoices().first { $0.name == name } } ?? (wanted["lang"] as? String).flatMap(AVSpeechSynthesisVoice.init(language:))
            if wanted["enqueue"] as? Bool != true { stop("interrupted") }
            jobs[ObjectIdentifier(words)] = Job(number: wanted["srcId"] as? Int, id: call.id, length: text.utf16.count)
            voice.speak(words)
            call.answer()
        case "stop": stop("cancelled"); call.answer()
        case "pause": voice.pauseSpeaking(at: .immediate); call.answer()
        case "resume": voice.continueSpeaking(); call.answer()
        case "isSpeaking": call.answer(voice.isSpeaking)
        case "getVoices": call.answer(Self.voices)
        default: call.unknown()
        }
    }

    /// Extensions that are off or gone fall silent.
    func keep(_ isWanted: (String) -> Bool) {
        let left = jobs.filter { isWanted($0.value.id) }
        guard left.count != jobs.count else { return }
        // The synthesizer cannot take back single texts.
        stop("cancelled")
    }

    private func stop(_ reason: String) {
        let old = jobs
        jobs = [:]
        for job in old.values { tell(job, reason, at: 0, last: true) }
        voice.stopSpeaking(at: .immediate)
    }

    private func tell(_ job: Job, _ type: String, at place: Int, length: Int? = nil, last: Bool = false) {
        guard let number = job.number else { return }
        var event: JSON = ["srcId": number, "type": type, "charIndex": place, "isFinalEvent": last]
        event["length"] = length
        onEvent(job.id, event)
    }

    /// The synthesizer calls from any thread.
    private func report(_ words: AVSpeechUtterance, _ type: String, _ place: NSRange? = nil) {
        let key = ObjectIdentifier(words), last = type == "end"
        DispatchQueue.main.async { [self] in
            guard let job = jobs[key] else { return }
            if last { jobs[key] = nil }
            tell(job, type, at: place?.location ?? (last ? job.length : 0), length: place?.length, last: last)
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) { report(utterance, "start") }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { report(utterance, "end") }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didPause utterance: AVSpeechUtterance) { report(utterance, "pause") }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didContinue utterance: AVSpeechUtterance) { report(utterance, "resume") }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString place: NSRange, utterance: AVSpeechUtterance) { report(utterance, "word", place) }
}
