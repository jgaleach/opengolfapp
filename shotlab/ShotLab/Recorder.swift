import AVFoundation
import CoreLocation
import CoreMotion
import SwiftUI

/// Records motion (100 a second), sound, height and, outside, GPS, all on one
/// clock: seconds from the start of the recording.
final class Recorder: NSObject, ObservableObject, CLLocationManagerDelegate {
    enum Phase: Equatable { case idle, pocketing(Int), going(Int), review }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var startedAt = Date.now
    @Published private(set) var goStartedAt = Date.now
    @Published var recording: Recording?
    @Published private(set) var traces: [Int: [Trace]] = [:]
    @Published var problem: String?

    private(set) var temp: URL?
    private(set) var goes = 1
    private(set) var seconds = 0

    private let motion = CMMotionManager()
    private let altimeter = CMAltimeter()
    private let gps = CLLocationManager()
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 1
        q.qualityOfService = .userInitiated
        return q
    }()
    private let voice = AVSpeechSynthesizer()
    private var engine: AVAudioEngine?
    private var observers: [NSObjectProtocol] = []
    private var motionFile: LineFile?
    private var heightFile: LineFile?
    private var gpsFile: LineFile?
    private var timer: Timer?
    private var zero = 0.0
    private let meter = Meter()
    private var fake: Timer?

    /// The phone's own clock, the one motion and sound are both stamped with.
    private static var clock: Double { ProcessInfo.processInfo.systemUptime }
    private var now: Double { Self.clock - zero }

    override init() {
        super.init()
        gps.delegate = self
        gps.desiredAccuracy = kCLLocationAccuracyBest
        gps.activityType = .fitness
    }

    // MARK: Start

    func start(_ s: Setup, pocketFor: Int = 8) {
        guard phase == .idle else { return }
        AVAudioApplication.requestRecordPermission { ok in
            DispatchQueue.main.async {
                if ok || Demo.on { self.begin(s, pocketFor) }
                else { self.problem = "Shot Lab can’t hear the strike. Turn on Microphone for it in Settings." }
            }
        }
    }

    private func begin(_ s: Setup, _ pocketFor: Int) {
        guard phase == .idle else { return }
        guard motion.isDeviceMotionAvailable || Demo.on else {
            problem = "This phone isn’t giving any motion."
            return
        }
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd HHmmss"
        let id = "\(stamp.string(from: .now)) \(s.kind.rawValue)"
        let dir = FileManager.default.temporaryDirectory.appending(path: id)
        do {
            try? FileManager.default.removeItem(at: dir)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            motionFile = try LineFile(dir.appending(path: "motion.csv"), "t,ax,ay,az,gx,gy,gz,rx,ry,rz,qw,qx,qy,qz")
            heightFile = try LineFile(dir.appending(path: "height.csv"), "t,metres,kPa")
            gpsFile = s.place == .outside ? try LineFile(dir.appending(path: "gps.csv"), "t,lat,lng,accuracy,speed,course") : nil
        } catch {
            problem = "There’s no room to record. \(error.localizedDescription)"
            return
        }
        temp = dir
        goes = s.goes
        seconds = s.goes == 1 ? 0 : s.seconds
        zero = Self.clock
        meter.reset()
        traces = [:]
        recording = Recording(
            id: id, date: .now, kind: s.kind, feet: s.kind.hasDistance ? s.feet : nil,
            secondFeet: s.kind == .twoPutts ? s.secondFeet : nil, pocket: s.pocket, place: s.place,
            length: 0, goes: [], cues: [], soundStart: nil, cutShort: nil,
            phone: Self.model, system: ProcessInfo.processInfo.operatingSystemVersionString)
        startMotion()
        do { try startSound(dir) } catch {
            // Motion alone is still worth having, but say so.
            recording?.cutShort = "no sound"
            Demo.note("no sound: \(error)")
            if !Demo.on {
                stopSensors()
                discard()
                problem = "The microphone wouldn’t start. Close any app that’s using it and try again."
                return
            }
        }
        if s.place == .outside {
            gps.requestWhenInUseAuthorization()
            gps.allowsBackgroundLocationUpdates = true
            gps.startUpdatingLocation()
        }
        // In the pocket: the screen goes dark and takes no touches, as on a call.
        pocketed(true)
        startedAt = .now
        phase = .pocketing(pocketFor)
        say("Put your phone \(s.pocket.spoken)", "pocket")
        timer = .scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        timer?.tolerance = 0.05
    }

    private func tick() {
        switch phase {
        case .pocketing(let left) where left > 1: phase = .pocketing(left - 1)
        case .pocketing: nextGo(1)
        case .going(let n):
            guard seconds > 0, Date.now.timeIntervalSince(goStartedAt) >= Double(seconds) - 0.2 else { return }
            if n < goes { nextGo(n + 1) } else {
                buzz()
                finish(nil, spoken: "All done")
            }
        default: break
        }
    }

    private func nextGo(_ n: Int) {
        closeGo()
        recording?.goes.append(Go(number: n, start: now, end: now))
        goStartedAt = .now
        phase = .going(n)
        buzz()
        say(goes == 1 ? "Go" : n == goes ? "Last one" : "\(n)", "go \(n)")
    }

    private func closeGo() {
        guard let i = recording?.goes.indices.last else { return }
        recording?.goes[i].end = now
    }

    private func buzz() {
        recording?.cues.append(Cue(t: now, what: "buzz"))
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
    }

    private func say(_ words: String, _ what: String) {
        recording?.cues.append(Cue(t: now, what: "voice: \(what)"))
        let u = AVSpeechUtterance(string: words)
        u.voice = AVSpeechSynthesisVoice(language: "en-GB")
        voice.speak(u)
    }

    // MARK: Stop

    func stop() {
        if case .pocketing = phase { return cancel() }
        finish(nil, spoken: nil)
    }

    func cancel() {
        stopSensors()
        discard()
    }

    private func finish(_ why: String?, spoken: String?) {
        guard case .going = phase else {
            // Interrupted on the way to the pocket: nothing to keep.
            if why != nil { cancel() }
            return
        }
        closeGo()
        recording?.length = now
        recording?.soundStart = meter.soundStart
        if let why { recording?.cutShort = why }
        if let spoken { say(spoken, "end") }
        stopSensors()
        // A go stopped as it began has nothing in it.
        if (recording?.goes.count ?? 0) > 1, let last = recording?.goes.last, last.end - last.start < 3 { recording?.goes.removeLast() }
        for g in recording?.goes ?? [] { traces[g.number] = meter.trace(from: g.start, to: g.end) }
        Demo.note("pictures made")
        phase = .review
    }

    private func stopSensors() {
        timer?.invalidate(); timer = nil
        fake?.invalidate(); fake = nil
        Demo.note("timers stopped")
        motion.stopDeviceMotionUpdates()
        altimeter.stopRelativeAltitudeUpdates()
        gps.stopUpdatingLocation()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        engine?.stop()
        Demo.note("engine stopped")
        engine?.inputNode.removeTap(onBus: 0)
        Demo.note("tap removed")
        engine = nil
        meter.closeSound()
        Demo.note("sound closed")
        queue.waitUntilAllOperationsAreFinished()
        Demo.note("queue empty")
        motionFile?.close(); heightFile?.close(); gpsFile?.close()
        motionFile = nil; heightFile = nil; gpsFile = nil
        pocketed(false)
    }

    private func pocketed(_ on: Bool) {
        MainActor.assumeIsolated {
            UIApplication.shared.isIdleTimerDisabled = on
            UIDevice.current.isProximityMonitoringEnabled = on
        }
    }

    func discard() {
        if let temp { try? FileManager.default.removeItem(at: temp) }
        clear()
    }

    func clear() {
        temp = nil
        recording = nil
        traces = [:]
        phase = .idle
    }

    // MARK: Sensors

    private func startMotion() {
        let zero = zero, meter = meter, file = motionFile, heights = heightFile
        if !motion.isDeviceMotionAvailable { return startFake() }
        motion.deviceMotionUpdateInterval = 0.01
        // No compass: it wanders indoors. Turning comes from the gyroscope alone.
        motion.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: queue) { m, _ in
            guard let m else { return }
            let t = m.timestamp - zero, a = m.userAcceleration, g = m.gravity, r = m.rotationRate, q = m.attitude.quaternion
            file?.add(String(format: "%.4f,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,%.6f,%.6f,%.6f,%.6f", t, a.x, a.y, a.z, g.x, g.y, g.z, r.x, r.y, r.z, q.w, q.x, q.y, q.z))
            meter.moved(t, (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot())
        }
        if CMAltimeter.isRelativeAltitudeAvailable() {
            altimeter.startRelativeAltitudeUpdates(to: queue) { d, _ in
                guard let d else { return }
                heights?.add(String(format: "%.3f,%.3f,%.5f", d.timestamp - zero, d.relativeAltitude.doubleValue, d.pressure.doubleValue))
            }
        }
    }

    private func startSound(_ dir: URL) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        try session.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try session.setActive(true)
        let engine = AVAudioEngine()
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw CocoaError(.featureUnsupported) }
        let file = try AVAudioFile(
            forWriting: dir.appending(path: "sound.m4a"),
            settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: format.sampleRate, AVNumberOfChannelsKey: format.channelCount, AVEncoderBitRateKey: 128_000],
            commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        let zero = zero, meter = meter
        meter.openSound(file)
        engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, when in
            let t = (when.isHostTimeValid ? AVAudioTime.seconds(forHostTime: when.hostTime) : ProcessInfo.processInfo.systemUptime) - zero
            meter.heard(t, buffer)
        }
        engine.prepare()
        try engine.start()
        self.engine = engine
        Demo.note("listening, \(format)")
        let centre = NotificationCenter.default
        observers.append(centre.addObserver(forName: AVAudioSession.interruptionNotification, object: session, queue: .main) { [weak self] n in
            if n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue { self?.finish("interrupted", spoken: nil) }
        })
        observers.append(centre.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            guard let self, let e = self.engine, !e.isRunning else { return }
            // Headphones came or went: carry on if the microphone is as it was.
            if e.inputNode.outputFormat(forBus: 0) == format, (try? e.start()) != nil { return }
            self.finish("the microphone changed", spoken: nil)
        })
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations ls: [CLLocation]) {
        for l in ls {
            // GPS keeps the time of day: moved on to the recording's clock.
            let t = now + l.timestamp.timeIntervalSinceNow
            gpsFile?.add(String(format: "%.3f,%.7f,%.7f,%.1f,%.2f,%.1f", t, l.coordinate.latitude, l.coordinate.longitude, l.horizontalAccuracy, l.speed, l.course))
        }
    }

    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {}

    /// The simulator has no motion: a made-up putt and walk, for testing the app.
    private func startFake() {
        let zero = zero, meter = meter, file = motionFile, queue = queue
        final class Count { var i = 0 }
        let c = Count()
        fake = .scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
            let upTo = Int((Self.clock - zero) * 100)
            while c.i < upTo {
                let t = Double(c.i) / 100, p = t.truncatingRemainder(dividingBy: 6)
                let a = p > 1 && p < 1.3 ? 0.6 * sin((p - 1) * 21) : p > 2.5 && p < 5 ? 0.25 * abs(sin(p * 6)) : 0.01
                queue.addOperation {
                    file?.add(String(format: "%.4f,%.5f,0,0,0,-1,0,0,0,0,1,0,0,0", t, a))
                    meter.moved(t, abs(a))
                }
                c.i += 1
            }
        }
    }

    private static var model: String {
        var s = utsname()
        uname(&s)
        return withUnsafeBytes(of: &s.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}

/// A tenth of a second: how hard it moved and how loud it was.
struct Trace: Identifiable {
    let id: Int
    let move: Double
    let sound: Double
}

/// The running peaks for the picture afterwards, and the sound file. Touched
/// from the motion and sound threads, so it's locked.
final class Meter: @unchecked Sendable {
    private let lock = NSLock()
    private var moves: [Int: Double] = [:]
    private var sounds: [Int: Double] = [:]
    private var file: AVAudioFile?
    private var first: Double?

    var soundStart: Double? { lock.withLock { first } }

    func reset() { lock.withLock { moves = [:]; sounds = [:]; first = nil } }
    func openSound(_ f: AVAudioFile) { lock.withLock { file = f } }
    func closeSound() { lock.withLock { file = nil } }

    func moved(_ t: Double, _ a: Double) {
        lock.withLock { moves[Int(t * 10), default: 0] = max(moves[Int(t * 10)] ?? 0, a) }
    }

    func heard(_ t: Double, _ b: AVAudioPCMBuffer) {
        lock.withLock {
            guard let file else { return }
            if first == nil { first = t }
            try? file.write(from: b)
            guard let x = b.floatChannelData?[0] else { return }
            var peak: Float = 0
            for i in 0..<Int(b.frameLength) { peak = max(peak, abs(x[i])) }
            sounds[Int(t * 10), default: 0] = max(sounds[Int(t * 10)] ?? 0, Double(peak))
        }
    }

    func trace(from a: Double, to b: Double) -> [Trace] {
        lock.withLock {
            guard b > a else { return [] }
            return (Int(a * 10)...Int(b * 10)).map { Trace(id: $0, move: moves[$0] ?? 0, sound: sounds[$0] ?? 0) }
        }
    }
}

/// A text file written a line at a time, a couple of hundred lines together.
final class LineFile: @unchecked Sendable {
    private let handle: FileHandle
    private let lock = NSLock()
    private var waiting: String
    private var count = 0
    private var open = true

    init(_ url: URL, _ head: String) throws {
        FileManager.default.createFile(atPath: url.path(percentEncoded: false), contents: nil)
        handle = try FileHandle(forWritingTo: url)
        waiting = head + "\n"
    }

    func add(_ line: String) {
        lock.withLock {
            guard open else { return }
            waiting += line + "\n"
            count += 1
            if count % 200 == 0 { flush() }
        }
    }

    func close() {
        lock.withLock {
            guard open else { return }
            flush()
            open = false
            try? handle.close()
        }
    }

    private func flush() {
        try? handle.write(contentsOf: Data(waiting.utf8))
        waiting = ""
    }
}
