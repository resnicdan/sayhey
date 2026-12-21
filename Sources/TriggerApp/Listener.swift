import AVFoundation
import AudioToolbox
import CoreAudio
import Foundation
import TriggerCore
import Speech

enum ListenerState: Equatable {
    case off
    case starting
    case listening(device: String)
    case noMicrophone
    case noPhrases
    case blocked(String)

    /// The state's name without its details, safe for the public log.
    var logName: String {
        switch self {
        case .off: return "off"
        case .starting: return "starting"
        case .listening: return "listening"
        case .noMicrophone: return "noMicrophone"
        case .noPhrases: return "noPhrases"
        case .blocked: return "blocked"
        }
    }
}

/// Streams the mic into on-device speech recognition and reports wake phrases.
/// Audio is never stored; recognition is forced on-device and re-checked for every request.
final class Listener: NSObject, SFSpeechRecognizerDelegate {
    var onMatch: ((Trigger) -> Void)?
    var onHeard: ((String) -> Void)?
    var onStateChange: ((ListenerState) -> Void)?

    private(set) var matcher = PhraseMatcher(triggers: [])

    private(set) var state: ListenerState = .off {
        didSet {
            guard state != oldValue else { return }
            log.info("state: \(self.state.logName, privacy: .public)")
            onStateChange?(state)
        }
    }

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var engine: AVAudioEngine?
    private var deviceID: AudioDeviceID?
    private let requestLock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var generation = 0
    private var recycleTimer: Timer?
    private var watchdogTimer: Timer?
    /// Uptime of the last audio buffer; guarded by `requestLock`.
    private var lastAudio: TimeInterval = 0
    private var stalls = 0
    private var restartWork: DispatchWorkItem?
    private var configObserver: NSObjectProtocol?
    private var deviceWatcher: DeviceWatcher?
    private var lastFire = Date.distantPast
    private var consecutiveErrors = 0
    private var wanted = false
    /// Set once microphone and speech access are confirmed; device changes never start audio before that.
    private var permitted = false

    override init() {
        super.init()
        recognizer?.delegate = self
        deviceWatcher = DeviceWatcher { [weak self] in self?.devicesChanged() }
    }

    /// Why recognition can't run on-device right now, or nil when it can.
    private var onDeviceProblem: String? {
        OnDeviceSpeech.problem(
            hasRecognizer: recognizer != nil,
            isAvailable: recognizer?.isAvailable ?? false,
            supportsOnDevice: recognizer?.supportsOnDeviceRecognition ?? false)
    }

    /// Stops audio and reports why on-device recognition can't run.
    private func blockOnDevice(_ problem: String) {
        log.error("on-device recognition unavailable")
        restartWork?.cancel()
        teardown()
        state = .blocked(problem)
    }

    /// Retries a blocked start once the recognizer becomes available again.
    func speechRecognizer(_ speechRecognizer: SFSpeechRecognizer, availabilityDidChange available: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self, available, self.wanted, case .blocked = self.state else { return }
            log.info("speech recognition available again")
            self.start(prompting: false)
        }
    }

    /// Replaces the phrases to listen for; a running pass restarts with the new ones.
    func setTriggers(_ triggers: [Trigger]) {
        let wasEmpty = matcher.isEmpty
        matcher = PhraseMatcher(triggers: triggers)
        guard wanted else { return }
        if matcher.isEmpty {
            restartWork?.cancel()
            teardown()
            state = .noPhrases
        } else if wasEmpty {
            start(prompting: false)
        } else if engine != nil {
            recycle(after: 0)
        }
    }

    /// `prompting` lets macOS ask for microphone and speech access if it hasn't yet.
    func start(prompting: Bool) {
        wanted = true
        guard !matcher.isEmpty else {
            teardown()
            state = .noPhrases
            return
        }
        state = .starting
        permitted = false
        checkPermissions(prompting: prompting) { [weak self] problem in
            guard let self, self.wanted, !self.matcher.isEmpty else { return }
            if let problem {
                self.state = .blocked(problem)
            } else {
                self.permitted = true
                self.startAudio()
            }
        }
    }

    func stop() {
        wanted = false
        stalls = 0
        restartWork?.cancel()
        teardown()
        state = .off
    }

    /// Re-picks the mic after a device, lid or display change.
    func devicesChanged() {
        guard wanted, permitted else { return }
        let pick = DevicePicker.pick(AudioDevices.inputDevices(), builtInUsable: AudioDevices.lidOpen)
        if pick?.id != deviceID {
            log.info("mic changed to \(pick?.name ?? "none", privacy: .private)")
            restartSoon()
        }
    }

    // MARK: - Setup

    private func checkPermissions(prompting: Bool, _ done: @escaping (String?) -> Void) {
        if !prompting,
           SFSpeechRecognizer.authorizationStatus() == .notDetermined
            || AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            return done("Finish setup to start listening")
        }
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                guard status == .authorized else { return done("Speech recognition permission is off") }
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    DispatchQueue.main.async {
                        guard granted else { return done("Microphone permission is off") }
                        done(self.onDeviceProblem)
                    }
                }
            }
        }
    }

    private func startAudio() {
        let began = Date()
        teardown()
        guard !matcher.isEmpty else {
            state = .noPhrases
            return
        }
        if let problem = onDeviceProblem { return blockOnDevice(problem) }
        let devices = AudioDevices.inputDevices()
        guard let device = DevicePicker.pick(devices, builtInUsable: AudioDevices.lidOpen) else {
            state = .noMicrophone
            return
        }

        let engine = AVAudioEngine()
        let input = engine.inputNode
        guard let unit = input.audioUnit else {
            state = .blocked("Audio input unavailable")
            return
        }
        var id = device.id
        let status = AudioUnitSetProperty(
            unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
            &id, UInt32(MemoryLayout<AudioDeviceID>.size))
        guard status == noErr else {
            log.error("couldn't select \(device.name, privacy: .private): \(status)")
            state = .blocked("Couldn't open \(device.name)")
            return
        }

        // The node's output format can still describe the previous default device, so tap
        // with the selected device's hardware format to avoid a sample-rate mismatch.
        let hardware = input.inputFormat(forBus: 0)
        log.info("""
            \(device.name, privacy: .private): hardware \(hardware.sampleRate) Hz \(hardware.channelCount) ch, \
            node \(input.outputFormat(forBus: 0).sampleRate) Hz
            """)
        guard hardware.sampleRate > 0, hardware.channelCount > 0,
              let format = AVAudioFormat(
                standardFormatWithSampleRate: hardware.sampleRate, channels: hardware.channelCount)
        else {
            state = .blocked("\(device.name) has no usable input")
            return
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.append(buffer)
        }
        // The engine posts this from its own queue and waits for observers, and releasing an
        // engine waits on that queue. Never make the post wait for the main thread.
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self, weak engine] _ in
            DispatchQueue.main.async {
                guard let self, let engine, self.engine === engine else { return }
                self.configurationChanged()
            }
        }

        do {
            engine.prepare()
            try engine.start()
        } catch {
            log.error("engine start failed: \(error.localizedDescription, privacy: .public)")
            input.removeTap(onBus: 0)
            state = .blocked("Couldn't start \(device.name)")
            return
        }
        self.engine = engine
        deviceID = device.id
        consecutiveErrors = 0
        markAudio()
        watchdogTimer = Timer.scheduledTimer(withTimeInterval: MicWatchdog.interval, repeats: true) { [weak self] _ in
            self?.checkAudio()
        }
        guard startTask() else { return }
        log.info("listening on \(device.name, privacy: .private) (\(Int(Date().timeIntervalSince(began) * 1000)) ms)")
        state = .listening(device: device.name)
    }

    private func teardown() {
        generation += 1
        recycleTimer?.invalidate()
        recycleTimer = nil
        watchdogTimer?.invalidate()
        watchdogTimer = nil
        endRequest()
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        engine = nil
        deviceID = nil
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
        configObserver = nil
    }

    /// Selecting a non-default mic makes the engine report a configuration change right after
    /// it starts. Only rebuild when the mic should change or the engine actually stopped.
    private func configurationChanged() {
        guard wanted, let engine else { return }
        let pick = DevicePicker.pick(AudioDevices.inputDevices(), builtInUsable: AudioDevices.lidOpen)
        guard pick?.id == deviceID else {
            log.info("audio configuration changed: switching mic")
            return restartSoon()
        }
        if engine.isRunning { return }
        do {
            try engine.start()
            log.info("audio configuration changed: engine resumed")
        } catch {
            log.info("audio configuration changed: rebuilding")
            restartSoon()
        }
    }

    private func markAudio() {
        requestLock.lock()
        lastAudio = ProcessInfo.processInfo.systemUptime
        requestLock.unlock()
    }

    /// Rebuilds the audio path when the mic has stopped delivering audio, which a device
    /// change can cause without any error or notification.
    private func checkAudio() {
        guard wanted, permitted, engine != nil else { return }
        requestLock.lock()
        let last = lastAudio
        requestLock.unlock()
        let silence = ProcessInfo.processInfo.systemUptime - last
        if silence < MicWatchdog.interval {
            stalls = 0
            return
        }
        guard MicWatchdog.shouldRebuild(secondsSinceAudio: silence, consecutiveStalls: stalls) else { return }
        stalls += 1
        log.error("no audio from the mic for \(Int(silence)) s: rebuilding")
        startAudio()
    }

    private func restartSoon() {
        restartWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.wanted, self.permitted else { return }
            self.startAudio()
        }
        restartWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    // MARK: - Recognition

    private func append(_ buffer: AVAudioPCMBuffer) {
        requestLock.lock()
        lastAudio = ProcessInfo.processInfo.systemUptime
        let current = request
        requestLock.unlock()
        current?.append(buffer)
    }

    private func endRequest() {
        requestLock.lock()
        let old = request
        request = nil
        requestLock.unlock()
        old?.endAudio()
        task?.cancel()
        task = nil
    }

    /// Starts a recognition request. Returns false, after blocking, when on-device recognition
    /// isn't available.
    @discardableResult
    private func startTask() -> Bool {
        guard engine != nil else { return false }
        if let problem = onDeviceProblem {
            blockOnDevice(problem)
            return false
        }
        guard let recognizer else { return false }
        generation += 1
        let current = generation

        let newRequest = SFSpeechAudioBufferRecognitionRequest()
        newRequest.shouldReportPartialResults = true
        newRequest.requiresOnDeviceRecognition = true
        newRequest.addsPunctuation = false
        newRequest.contextualStrings = matcher.contextualStrings
        requestLock.lock()
        request = newRequest
        requestLock.unlock()

        task = recognizer.recognitionTask(with: newRequest) { [weak self] result, error in
            DispatchQueue.main.async { self?.handle(result, error, current) }
        }
        recycleTimer?.invalidate()
        recycleTimer = Timer.scheduledTimer(withTimeInterval: 45, repeats: false) { [weak self] _ in
            self?.recycle(after: 0)
        }
        return true
    }

    private func handle(_ result: SFSpeechRecognitionResult?, _ error: Error?, _ taskGeneration: Int) {
        guard taskGeneration == generation, wanted else { return }

        if let result {
            consecutiveErrors = 0
            let texts = result.transcriptions.map(\.formattedString)
            if let best = texts.first, !best.isEmpty {
                onHeard?(best)
            }
            if let trigger = matcher.firstMatch(in: texts) {
                if Date().timeIntervalSince(lastFire) > 1.5 {
                    lastFire = Date()
                    log.info("matched \(trigger.phrase, privacy: .private)")
                    onMatch?(trigger)
                }
                return recycle(after: 0)
            }
            if result.isFinal { return recycle(after: 0) }
        }

        if let error = error as NSError? {
            // 1110 = no speech heard; normal after silence.
            if error.code == 1110 { return recycle(after: 0) }
            consecutiveErrors += 1
            log.error("recognition error \(error.domain, privacy: .public) \(error.code)")
            recycle(after: min(0.5 * pow(2, Double(consecutiveErrors - 1)), 15))
        }
    }

    /// Ends the current recognition pass and starts a fresh one, clearing the transcript.
    private func recycle(after delay: TimeInterval) {
        generation += 1
        recycleTimer?.invalidate()
        endRequest()
        if delay == 0 {
            startTask()
            return
        }
        let expected = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.wanted, self.generation == expected else { return }
            self.startTask()
        }
    }
}
