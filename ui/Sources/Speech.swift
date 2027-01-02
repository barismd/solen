import AVFoundation

/// chrome.tts: reads texts of extensions aloud, one after the other. The voices are those of iOS and those that
/// extensions bring with chrome.ttsEngine.
final class Speech: NSObject, AVSpeechSynthesizerDelegate {
    private final class Job {
        let asker, text: String, options: JSON, request: Int
        /// The extension that speaks, or iOS.
        let engine: String?
        var words: AVSpeechUtterance?
        var place = 0
        init(_ asker: String, _ text: String, _ options: JSON, _ engine: String?, _ request: Int) { (self.asker, self.text, self.options, self.engine, self.request) = (asker, text, options, engine, request) }
    }
    private lazy var voice: AVSpeechSynthesizer = {
        let voice = AVSpeechSynthesizer()
        voice.delegate = self
        return voice
    }()
    private var waiting: [Job] = [], current: Job?, paused = false, requests = 0
    /// The name of an event, its arguments and the extension.
    var send: (String, [Any], String) -> Void = { _, _, _ in }
    /// The voices of extensions, as in chrome.tts.getVoices.
    var added: () -> [JSON] = { [] }

    private static let events = ["start", "end", "word", "interrupted", "cancelled", "pause", "resume"]
    private static let own: [JSON] = AVSpeechSynthesisVoice.speechVoices().map {
        var voice: JSON = ["voiceName": $0.name, "lang": $0.language, "remote": false, "eventTypes": events]
        if $0.gender != .unspecified { voice["gender"] = $0.gender == .male ? "male" : "female" }
        return voice
    }

    func call(_ call: Call) {
        switch call.name {
        case "speak":
            let wanted = call.object(1), text = call.text(0) ?? ""
            guard text.count <= 32768 else { return call.fail("Utterance length is too long.") }
            let voice = choose(wanted)
            if voice == nil, wanted["extensionId"] is String || wanted["requiredEventTypes"] is [Any] { return call.fail("No matching voice found.") }
            if wanted["enqueue"] as? Bool != true { stop("interrupted") }
            requests += 1
            waiting.append(Job(call.id, text, voice.map { voice in wanted.merging(["voiceName", "lang"].compactMap { key in voice[key].map { (key, $0) } }) { $1 } } ?? wanted, voice?["extensionId"] as? String, requests))
            call.answer()
            next()
        case "stop": stop("cancelled"); call.answer()
        case "pause", "resume":
            let pause = call.name == "pause"
            call.answer()
            guard paused != pause else { return }
            paused = pause
            if let engine = current?.engine { send(pause ? "ttsEngine.onPause" : "ttsEngine.onResume", [], engine) } else if pause { voice.pauseSpeaking(at: .immediate) } else { voice.continueSpeaking() }
            if !pause { next() }
        case "isSpeaking": call.answer(current != nil)
        case "getVoices": call.answer(Self.own + added())
        default: call.unknown()
        }
    }

    /// The voice that fits best, or nil for the one that iOS takes by itself.
    private func choose(_ wanted: JSON) -> JSON? {
        let needed = Set(wanted["requiredEventTypes"] as? [String] ?? []), language = (wanted["lang"] as? String)?.lowercased(), name = wanted["voiceName"] as? String
        guard name != nil || language != nil || !needed.isEmpty || wanted["gender"] is String || wanted["extensionId"] is String else { return nil }
        func points(_ voice: JSON) -> Int {
            let own = (voice["lang"] as? String ?? "").lowercased()
            var points = 0
            if let name, voice["voiceName"] as? String == name { points += 64 }
            if let language { points += own == language ? 32 : own.prefix(2) == language.prefix(2) ? 16 : -16 }
            if let gender = wanted["gender"] as? String, voice["gender"] as? String == gender { points += 4 }
            if voice["extensionId"] == nil { points += 1 }
            return points
        }
        let all = (Self.own + added()).filter { voice in
            needed.isSubset(of: voice["eventTypes"] as? [String] ?? []) && (wanted["extensionId"] as? String).map { $0 == voice["extensionId"] as? String } ?? true
        }
        // iOS has one voice for each language that it prefers.
        let usual = language.flatMap(AVSpeechSynthesisVoice.init(language:))?.name
        func rank(_ voice: JSON) -> Int { points(voice) * 2 + (usual != nil && voice["voiceName"] as? String == usual ? 1 : 0) }
        let best = all.max { rank($0) < rank($1) }
        // Rather the usual voice than one that speaks another language.
        return best.flatMap { points($0) >= 0 || wanted["extensionId"] is String ? $0 : nil }
    }

    private func next() {
        guard current == nil, !paused, !waiting.isEmpty else { return }
        let job = waiting.removeFirst()
        current = job
        if let engine = job.engine {
            return send("ttsEngine.onSpeak", [job.text, job.options.filter { ["voiceName", "lang", "gender", "rate", "pitch", "volume"].contains($0.key) && !($0.value is NSNull) }, job.request], engine)
        }
        let words = AVSpeechUtterance(string: job.text)
        words.rate = min(max(Float(job.options["rate"] as? Double ?? 1) * AVSpeechUtteranceDefaultSpeechRate, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
        words.pitchMultiplier = min(max(Float(job.options["pitch"] as? Double ?? 1), 0.5), 2)
        words.volume = min(max(Float(job.options["volume"] as? Double ?? 1), 0), 1)
        words.voice = (job.options["voiceName"] as? String).flatMap { name in AVSpeechSynthesisVoice.speechVoices().first { $0.name == name && $0.language == job.options["lang"] as? String ?? $0.language } }
        job.words = words
        voice.speak(words)
    }

    /// chrome.ttsEngine.sendTtsEvent: an extension speaks and tells how far it is.
    func report(_ call: Call, _ known: [JSON]) {
        let event = call.object(1), type = event["type"] as? String ?? ""
        guard known.contains(where: { ($0["eventTypes"] as? [String] ?? []).contains(type) }) else { return call.fail("Cannot send an event type that is not declared in the extension manifest.") }
        call.answer()
        guard let job = current, job.engine == call.id, job.request == call.number(0) else { return }
        report(job, type, at: event["charIndex"] as? Int, length: event["length"] as? Int, error: event["errorMessage"] as? String)
    }

    /// Extensions that are off or gone fall silent.
    func keep(_ isWanted: (String) -> Bool) {
        waiting.removeAll { !isWanted($0.asker) || !($0.engine.map(isWanted) ?? true) }
        guard let job = current else { return }
        if !isWanted(job.asker) { halt(); current = nil; next() } else if let engine = job.engine, !isWanted(engine) { report(job, "error", error: "The voice is gone.") }
    }

    private func stop(_ reason: String) {
        let old = waiting, last = current
        (waiting, current, paused) = ([], nil, false)
        if let last { tell(last, reason, last: true); halt(last) }
        for job in old { tell(job, "cancelled", last: true) }
    }

    private func halt(_ job: Job? = nil) {
        if let engine = (job ?? current)?.engine { send("ttsEngine.onStop", [], engine) } else { voice.stopSpeaking(at: .immediate) }
    }

    private func report(_ job: Job, _ type: String, at place: Int? = nil, length: Int? = nil, error: String? = nil) {
        let last = ["end", "interrupted", "cancelled", "error"].contains(type)
        job.place = place ?? (type == "end" ? job.text.utf16.count : job.place)
        tell(job, type, length: length, error: error, last: last)
        if last { current = nil; next() }
    }

    private func tell(_ job: Job, _ type: String, length: Int? = nil, error: String? = nil, last: Bool = false) {
        guard let number = job.options["srcId"] as? Int else { return }
        var event: JSON = ["srcId": number, "type": type, "charIndex": job.place, "isFinalEvent": last]
        event["length"] = length
        event["errorMessage"] = error
        send("tts.onEvent", [event], job.asker)
    }

    /// The synthesizer calls from any thread.
    private func heard(_ words: AVSpeechUtterance, _ type: String, _ place: NSRange? = nil) {
        DispatchQueue.main.async { [self] in
            if let job = current, job.words === words { report(job, type, at: place?.location, length: place?.length) }
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) { heard(utterance, "start") }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { heard(utterance, "end") }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didPause utterance: AVSpeechUtterance) { heard(utterance, "pause") }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didContinue utterance: AVSpeechUtterance) { heard(utterance, "resume") }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString place: NSRange, utterance: AVSpeechUtterance) { heard(utterance, "word", place) }
}
