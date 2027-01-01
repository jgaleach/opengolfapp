import SwiftUI

/// On screen while it records, though mostly in a pocket.
struct LiveView: View {
    @EnvironmentObject private var recorder: Recorder

    var body: some View {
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
        .background(.white)
    }
}

/// Each go with its picture: switch off any that went wrong, then keep or bin.
struct ReviewView: View {
    @EnvironmentObject private var recorder: Recorder
    @EnvironmentObject private var store: Store
    @State private var failed: String?

    var body: some View {
        let r = recorder.recording
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(r?.name ?? "").font(.largeTitle.weight(.bold)).accessibilityAddTraits(.isHeader)
                Text("Switch off any that went wrong. Green is movement, orange is sound.").font(.subheadline).foregroundStyle(Look.dim).padding(.top, 4)
                if let c = r?.cutShort { Text(c == "no sound" ? "This one has no sound." : "It stopped early: \(c).").font(.subheadline).foregroundStyle(Look.orange).padding(.top, 4) }
                LazyVStack(spacing: 0) {
                    ForEach(r?.goes ?? []) { g in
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
                        .padding(.vertical, 12)
                        Divider()
                    }
                }
                .padding(.top, 10)
            }
            .foregroundStyle(Look.ink)
            .padding(.horizontal, 16)
            .padding(.top, 20)
        }
        .background(.white)
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 10) {
                BigButton(title: "Bin", filled: false, danger: true) { recorder.discard() }.frame(width: 110)
                BigButton(title: (r?.goes.count ?? 0) > 1 ? "Keep \(r?.kept ?? 0)" : "Keep", action: save)
                    .disabled(r?.kept == 0)
                    .opacity(r?.kept == 0 ? 0.4 : 1)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.white)
        }
        .alert("Not saved", isPresented: Binding(get: { failed != nil }, set: { if !$0 { failed = nil } })) { Button("OK") {} } message: { Text(failed ?? "") }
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

/// Movement above the line, sound below, a stroke for each tenth of a second.
struct TraceView: View {
    let trace: [Trace]

    var body: some View {
        Canvas { c, size in
            guard trace.count > 1 else { return }
            let top = max(trace.map(\.move).max() ?? 0, 0.3), loud = max(trace.map(\.sound).max() ?? 0, 0.1)
            let step = size.width / CGFloat(trace.count), mid = size.height / 2
            var up = Path(), down = Path()
            for (i, p) in trace.enumerated() {
                let x = (CGFloat(i) + 0.5) * step
                up.move(to: CGPoint(x: x, y: mid)); up.addLine(to: CGPoint(x: x, y: mid - mid * p.move / top))
                down.move(to: CGPoint(x: x, y: mid)); down.addLine(to: CGPoint(x: x, y: mid + mid * p.sound / loud))
            }
            c.stroke(up, with: .color(Look.green), lineWidth: max(0.8, step * 0.7))
            c.stroke(down, with: .color(Look.orange), lineWidth: max(0.8, step * 0.7))
        }
    }
}
