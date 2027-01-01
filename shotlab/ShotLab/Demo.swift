import Foundation

/// Plays the app by itself in the simulator, for the check on GitHub. Never on a phone.
enum Demo {
    #if targetEnvironment(simulator)
    static let on = ProcessInfo.processInfo.arguments.contains("-demo")
    #else
    static let on = false
    #endif
    static var startsOnList: Bool { on && ProcessInfo.processInfo.arguments.contains("-list") }

    /// Two goes of six seconds, kept, then the zip: what a real one does, sped up.
    @MainActor static func play(_ recorder: Recorder, _ setup: Setup, _ store: Store) async {
        guard on, !startsOnList else { return }
        try? await Task.sleep(for: .seconds(6))
        setup.kind = .putt; setup.feet = 6; setup.goes = 5; setup.seconds = 6
        recorder.start(setup, pocketFor: 6)
        while recorder.phase != .review { try? await Task.sleep(for: .seconds(0.5)) }
        try? await Task.sleep(for: .seconds(8))
        recorder.recording?.goes[1].keep = false
        if let r = recorder.recording, let t = recorder.temp { do { try store.keep(r, from: t); recorder.clear() } catch { print("DEMO FAILED \(error)") } }
        do {
            let z = try store.zipAll()
            try FileManager.default.copyItem(at: z, to: .documentsDirectory.appending(path: "all.zip"))
        } catch { print("DEMO FAILED \(error)") }
    }
}
