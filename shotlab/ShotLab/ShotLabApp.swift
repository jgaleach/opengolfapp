import SwiftUI

@main
struct ShotLabApp: App {
    @StateObject private var store = Store()
    @StateObject private var setup = Setup()
    @StateObject private var recorder = Recorder()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(setup)
                .environmentObject(recorder)
                .tint(Look.green)
                .preferredColorScheme(.light)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var recorder: Recorder
    @EnvironmentObject private var setup: Setup
    @EnvironmentObject private var store: Store
    @State private var tab = Demo.startsOnList ? 1 : 0

    var body: some View {
        // Swapped, not presented over the top: a cover kept rebuilding itself
        // when the review came in.
        ZStack {
            switch recorder.phase {
            case .idle:
                TabView(selection: $tab) {
                    Tab("Record", systemImage: "record.circle", value: 0) { SetupView() }
                    Tab("Recordings", systemImage: "list.bullet", value: 1) { RecordingsView { tab = 0 } }
                }
            case .review: ReviewView()
            default: LiveView()
            }
        }
        .task { await Demo.play(recorder, setup, store) }
    }
}
