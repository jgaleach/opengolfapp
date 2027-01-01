import Charts
import SwiftUI

/// Shown from Start until it's kept or binned.
struct RecordingView: View {
    @EnvironmentObject private var recorder: Recorder

    var body: some View {
        Group {
            switch recorder.phase {
            case .review: ReviewView()
            default: live
            }
        }
        .background(.white)
        .interactiveDismissDisabled()
    }

    private var live: some View {
        VStack(spacing: 14) {
            Text(recorder.recording?.name ?? "").font(.headline).foregroundStyle(Look.dim).padding(.top, 20)
            Spacer()
            switch recorder.phase {
            case .pocketing(let left):
                Text("\(left)").font(.system(size: 110, weight: .bold)).monospacedDigit().contentTransition(.numericText(countsDown: true)).animation(.snappy, value: left)
                Text("Put your phone \(recorder.recording?.pocket.spoken ?? "away")").font(.title2.weight(.semibold)).multilineTextAlignment(.center)
                Text("It buzzes when it’s time to go.").foregroundStyle(Look.dim)
            case .going(let n):
                Text(recorder.goes == 1 ? "Recording" : "\(n) of \(recorder.goes)").font(.system(size: 64, weight: .bold)).monospacedDigit()
                TimelineView(.periodic(from: .now, by: 1)) { c in
                    let gone = max(0, Int(c.date.timeIntervalSince(recorder.goStartedAt)))
                    Text(recorder.seconds > 0 ? "\(n == recorder.goes ? "Finishes" : "Next") in \(max(0, recorder.seconds - gone))" : "\(gone / 60):\(String(format: "%02d", gone % 60))").font(.title3).monospacedDigit().foregroundStyle(Look.dim)
                }
                Text(recorder.recording?.kind.steps ?? "").font(.title3).multilineTextAlignment(.center).padding(.top, 12)
            default: EmptyView()
            }
            Spacer()
            if case .pocketing = recorder.phase { BigButton(title: "Cancel", filled: false) { recorder.cancel() } }
            else { BigButton(title: "Stop") { recorder.stop() } }
        }
        .foregroundStyle(Look.ink)
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity)
    }
}

/// Each go with its picture: switch off any that went wrong, then keep or bin.
struct ReviewView: View {
    @EnvironmentObject private var recorder: Recorder
    @EnvironmentObject private var store: Store
    @State private var failed: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(recorder.recording?.goes ?? []) { g in
                        VStack(alignment: .leading, spacing: 6) {
                            Toggle(isOn: keep(g)) {
                                HStack(spacing: 10) {
                                    Text("\(g.number)").font(.headline)
                                    Text("\(Int((g.end - g.start).rounded())) seconds").font(.subheadline).foregroundStyle(Look.dim)
                                }
                            }
                            .tint(Look.green)
                            .accessibilityLabel("Keep number \(g.number)")
                            TraceView(trace: recorder.traces[g.number] ?? []).frame(height: 54).opacity(g.keep ? 1 : 0.3).accessibilityHidden(true)
                        }
                        .listRowSeparatorTint(Look.line)
                    }
                } header: {
                    Text("Switch off any that went wrong. Green is movement, orange is sound.").font(.subheadline).foregroundStyle(Look.dim).textCase(nil)
                } footer: {
                    if let c = recorder.recording?.cutShort { Text(c == "no sound" ? "This one has no sound." : "It stopped early: \(c).") }
                }
            }
            .listStyle(.plain)
            .navigationTitle(recorder.recording?.name ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 10) {
                    BigButton(title: "Bin", filled: false, danger: true) { recorder.discard() }.frame(width: 110)
                    BigButton(title: "Keep\((recorder.recording?.goes.count ?? 0) > 1 ? " \(recorder.recording?.kept ?? 0)" : "")", action: save)
                        .disabled(recorder.recording?.kept == 0)
                        .opacity(recorder.recording?.kept == 0 ? 0.4 : 1)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.white)
            }
            .alert("Not saved", isPresented: Binding(get: { failed != nil }, set: { if !$0 { failed = nil } })) { Button("OK") {} } message: { Text(failed ?? "") }
        }
    }

    private func keep(_ g: Go) -> Binding<Bool> {
        Binding(get: { recorder.recording?.goes.first { $0.id == g.id }?.keep ?? true },
                set: { on in
                    if let i = recorder.recording?.goes.firstIndex(where: { $0.id == g.id }) { recorder.recording?.goes[i].keep = on }
                })
    }

    private func save() {
        guard let r = recorder.recording, let temp = recorder.temp else { return }
        do {
            try store.keep(r, from: temp)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            recorder.clear()
        } catch { failed = error.localizedDescription }
    }
}

struct TraceView: View {
    let trace: [Trace]

    var body: some View {
        let first = trace.first?.id ?? 0
        let top = max(trace.map(\.move).max() ?? 0, 0.3), loud = max(trace.map(\.sound).max() ?? 0, 0.1)
        Chart(trace) { p in
            BarMark(x: .value("Time", Double(p.id - first) / 10), yStart: .value("", 0), yEnd: .value("Movement", p.move / top), width: .fixed(1.5)).foregroundStyle(Look.green)
            BarMark(x: .value("Time", Double(p.id - first) / 10), yStart: .value("", 0), yEnd: .value("Sound", -p.sound / loud), width: .fixed(1.5)).foregroundStyle(Look.orange)
        }
        .chartYScale(domain: -1...1)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
    }
}
