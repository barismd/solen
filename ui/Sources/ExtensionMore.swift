import SwiftUI

/// What extensions decide with chrome.privacy about things that Solen itself does and the engine does not.
struct Wishes {
    var savesPasswords = true, asksSearchEngine = true
    private var fillsDetails = true
    /// Websites whose forms Solen leaves alone.
    private var spared: [String] = []

    init() {}
    init(_ values: JSON) {
        func allows(_ name: String) -> Bool { values[name] as? Bool ?? true }
        savesPasswords = allows("passwordSavingEnabled")
        asksSearchEngine = allows("searchSuggestEnabled")
        fillsDetails = allows("autofillEnabled") && allows("autofillAddressEnabled")
        spared = (values["autofillSettings"] as? [JSON] ?? []).filter { !Set($0["blockedTypes"] as? [String] ?? []).isDisjoint(with: ["contact_info", "all"]) }.compactMap { $0["urlPattern"] as? String }
    }

    func fillsDetails(on address: String) -> Bool { fillsDetails && !spared.contains { matches($0, address) } }
}

// MARK: chrome.ttsEngine

extension Extensions {
    /// The voices of an extension in the form of chrome.tts: those of its manifest, or what it set later.
    private func voices(of one: Extension) -> [JSON] {
        let given = saved[one.id]?["voices"] as? [JSON] ?? (one.manifest["tts_engine"] as? JSON)?["voices"] as? [JSON] ?? []
        return given.map { voice in
            var known: JSON = ["extensionId": one.id, "voiceName": voice["voiceName"] ?? voice["voice_name"] ?? one.name, "remote": voice["remote"] as? Bool ?? false]
            known["lang"] = voice["lang"] as? String
            known["gender"] = voice["gender"] as? String
            known["eventTypes"] = (voice["eventTypes"] ?? voice["event_types"]) as? [String] ?? []
            return known
        }
    }

    /// Only extensions that would answer count.
    var voices: [JSON] {
        list.filter { $0.enabled && $0.manifest["tts_engine"] != nil && listens($0.id, "ttsEngine.onSpeak") && listens($0.id, "ttsEngine.onStop") }.flatMap(voices(of:))
    }

    func ttsEngineCall(_ call: Call, _ one: Extension) {
        switch call.name {
        case "updateVoices":
            let new = call.value(0) as? [JSON] ?? []
            guard new.allSatisfy({ $0["extensionId"] as? String ?? one.id == one.id }) else { return call.fail("Extension id mismatch.") }
            keep("voices", new, for: one.id)
            send("tts.onVoicesChanged", [])
            call.answer()
        case "sendTtsEvent": speech.report(call, voices(of: one))
        // Nothing on iOS asks for the languages of an extension.
        case "updateLanguage": call.answer()
        default: call.unknown()
        }
    }
}

// MARK: Recording tabs

extension Extensions {
    func recordingCall(_ call: Call) {
        switch call.name {
        case "chooseTab":
            guard let screen else { return call.answer() }
            let request = call.text(2) ?? "", asking = model.tabs.first { $0.number == call.tab }
            let tabs = model.tabs(private: false).filter { !$0.address.isEmpty && $0 !== asking }
            var open: Call? = call
            let sheet = UIHostingController(rootView: TabChooser(who: call.text(0) ?? "", here: asking, tabs: tabs, offersSound: call.value(1) as? Bool == true) { [weak self] tab, sound in
                self?.choosing[request] = nil
                guard let call = open else { return }
                open = nil
                guard let tab else { return call.answer() }
                // A tab that sleeps gets a page and with it a new number.
                self?.model.wake(tab)
                call.answer(tab.number, sound)
            })
            sheet.sheetPresentationController?.detents = [.medium(), .large()]
            choosing[request] = { [weak sheet] in sheet?.dismiss(animated: true) }
            screen.presentOnTop(sheet)
        case "cancelChooseTab":
            choosing[call.text(0) ?? ""]?()
            call.answer()
        case "captureStarted":
            guard let id = call.text(0) else { return call.answer() }
            // The answer comes when the user ends the recording.
            recordings[id] = call
            markRecorded()
            let one = URL(string: call.text(1) ?? "")?.host(), who = one.flatMap(find)?.name ?? one ?? ""
            let name = model.tabs.first { $0.number == call.tab }?.name ?? ""
            screen?.showBanner(Banner(key: "recording " + id, title: String(format: L("“%@” is being recorded"), name), text: String(format: L("%@ sees and hears this tab."), who),
                                      image: UIImage(systemName: "record.circle")?.withTintColor(.systemRed, renderingMode: .alwaysOriginal), buttons: [L("Stop Recording")], stays: false) { [weak self] event in
                if case .button = event { self?.stopRecording(id) }
            })
        default:
            let id = call.text(0) ?? ""
            recordings[id] = nil
            markRecorded()
            screen?.hideBanner("recording " + id)
            call.answer()
        }
    }

    func stopRecording(_ id: String) {
        recordings.removeValue(forKey: id)?.answer(true)
        markRecorded()
    }

    /// The mark in the tab bar and the overview stays for as long as the recording runs.
    private func markRecorded() {
        let numbers = Set(recordings.values.map(\.tab))
        for tab in model.tabs where tab.recorded != numbers.contains(tab.number) { tab.recorded.toggle() }
    }
}

private struct TabChooser: View {
    let who: String
    /// The tab that asks.
    let here: Tab?
    let tabs: [Tab]
    let offersSound: Bool
    let done: (Tab?, Bool) -> Void
    @State private var sound = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let here { row(here, L("This Tab")) }
                    ForEach(tabs) { row($0, $0.name) }
                } header: { Text(String(format: L("%@ wants to record a tab. Choose which one."), who)).textCase(nil) }
                if offersSound { Toggle(L("Also record its sound"), isOn: $sound) }
            }
            .navigationTitle(L("Record a Tab"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } } }
        }
        .onDisappear { done(nil, false) }
    }

    private func row(_ tab: Tab, _ name: String) -> some View {
        Button { done(tab, offersSound && sound); dismiss() } label: {
            HStack(spacing: 12) {
                Icon(image: tab.icon, name: tab.name, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).lineLimit(1).foregroundStyle(Color.primary)
                    Text(tab.host).font(.caption).lineLimit(1).foregroundStyle(Color.secondary)
                }
            }
        }
    }
}

// MARK: chrome.system

extension Extensions {
    func systemCall(_ call: Call) {
        switch call.space + "." + call.name {
        case "system.cpu.getInfo":
            call.answer(["numOfProcessors": ProcessInfo.processInfo.activeProcessorCount, "archName": "arm64", "modelName": "Apple", "features": [String](), "processors": processors, "temperatures": [Double]()] as JSON)
        case "system.memory.getInfo": call.answer(["capacity": ProcessInfo.processInfo.physicalMemory, "availableCapacity": os_proc_available_memory()] as JSON)
        // Of the storage only its size: how much is free says something about the user.
        case "system.storage.getInfo": call.answer([["id": "main", "name": UIDevice.current.model, "type": "fixed", "capacity": storage] as JSON])
        case "system.storage.ejectDevice": call.answer("no_such_device")
        case "system.display.getInfo": call.answer([display])
        case "system.display.getDisplayLayout": call.answer([[String: Any]]())
        default: call.fail("Not available on this device.")
        }
    }

    private var storage: Int { (try? URL.documentsDirectory.resourceValues(forKeys: [.volumeTotalCapacityKey]))?.volumeTotalCapacity ?? 0 }

    /// How long each processor has worked, in milliseconds.
    private var processors: [JSON] {
        var count: natural_t = 0, info: processor_info_array_t?, size: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &size) == KERN_SUCCESS, let info else { return [] }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(size) * vm_size_t(MemoryLayout<integer_t>.stride)) }
        return (0..<Int(count)).map { index in
            func time(_ state: Int32) -> Double { Double(UInt32(bitPattern: info[index * Int(CPU_STATE_MAX) + Int(state)])) * 10 }
            let user = time(CPU_STATE_USER) + time(CPU_STATE_NICE), kernel = time(CPU_STATE_SYSTEM), idle = time(CPU_STATE_IDLE)
            return ["usage": ["user": user, "kernel": kernel, "idle": idle, "total": user + kernel + idle]]
        }
    }

    private var display: JSON {
        let screen = self.screen?.view.window?.windowScene?.screen, size = screen?.bounds.size ?? .zero, scale = screen?.scale ?? 2
        let bounds: JSON = ["left": 0, "top": 0, "width": Int(size.width), "height": Int(size.height)]
        return ["id": "1", "name": UIDevice.current.model, "mirroringSourceId": "", "mirroringDestinationIds": [String](), "isPrimary": true, "isInternal": true, "isEnabled": true, "activeState": "active", "isUnified": false,
                "dpiX": 132 * scale, "dpiY": 132 * scale, "rotation": 0, "bounds": bounds, "workArea": bounds, "overscan": ["left": 0, "top": 0, "right": 0, "bottom": 0], "modes": [Any](), "hasTouchSupport": true, "hasAccelerometerSupport": true,
                "availableDisplayZoomFactors": [1], "displayZoomFactor": 1]
    }
}
