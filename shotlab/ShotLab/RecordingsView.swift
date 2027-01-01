import SwiftUI

/// What's still to record for the first session, and everything kept so far.
struct RecordingsView: View {
    let goRecord: () -> Void
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var setup: Setup
    @State private var zip: Zip?
    @State private var busy = false
    @State private var failed: String?
    @State private var deleting: Recording?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(PlanItem.first) { p in
                        let done = p.done(in: store.all)
                        Button {
                            setup.kind = p.kind
                            if let f = p.feet { setup.feet = f }
                            goRecord()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: done >= p.target ? "checkmark.circle.fill" : "circle").foregroundStyle(done >= p.target ? Look.green : Look.line).font(.title3)
                                Text(p.title).foregroundStyle(Look.ink)
                                Spacer()
                                Text("\(done) of \(p.target)").monospacedDigit().foregroundStyle(Look.dim)
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Look.dim)
                            }
                            .frame(minHeight: 32)
                        }
                        .accessibilityHint("Sets it up to record")
                    }
                } header: { heading("First session") }
                Section {
                    if store.all.isEmpty { Text("Nothing recorded yet.").foregroundStyle(Look.dim) }
                    ForEach(store.all) { r in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.name)
                            Text("\(r.date.formatted(date: .abbreviated, time: .shortened)), \(r.kept) kept").font(.subheadline).foregroundStyle(Look.dim)
                        }
                        .swipeActions { Button("Delete") { deleting = r }.tint(.red) }
                    }
                } header: { heading("Recordings") }
            }
            .listStyle(.plain)
            .navigationTitle("Recordings")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(action: share) { if busy { ProgressView() } else { Label("Share all", systemImage: "square.and.arrow.up") } }.disabled(store.all.isEmpty || busy)
                }
            }
            .sheet(item: $zip) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
            .alert("Couldn’t share", isPresented: Binding(get: { failed != nil }, set: { if !$0 { failed = nil } })) { Button("OK") {} } message: { Text(failed ?? "") }
            .confirmationDialog("Delete this recording?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { r in
                Button("Delete", role: .destructive) { store.delete(r) }
            } message: { Text("\($0.name). It can’t be brought back.") }
        }
    }

    private func heading(_ s: String) -> some View { Text(s).font(.title3.weight(.bold)).foregroundStyle(Look.ink).textCase(nil) }

    private func share() {
        busy = true
        let store = store
        DispatchQueue.global(qos: .userInitiated).async {
            let made = Result { try store.zipAll() }
            DispatchQueue.main.async {
                busy = false
                switch made {
                case .success(let url): zip = Zip(url: url)
                case .failure(let e): failed = e.localizedDescription
                }
            }
        }
    }
}

struct Zip: Identifiable {
    let url: URL
    var id: URL { url }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
    func updateUIViewController(_ v: UIActivityViewController, context: Context) {}
}
