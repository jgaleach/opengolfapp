import SwiftUI

/// What's about to be done, how far, and where the phone is.
struct SetupView: View {
    @EnvironmentObject private var setup: Setup
    @EnvironmentObject private var recorder: Recorder

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    VStack(alignment: .leading, spacing: 8) {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                            ForEach(Kind.allCases) { k in Choice(title: k.title, on: setup.kind == k) { withAnimation(.snappy) { setup.kind = k } } }
                        }
                        Text(setup.kind.steps).font(.subheadline).foregroundStyle(Look.dim).padding(.top, 2)
                    }
                    if setup.kind.hasDistance {
                        VStack(spacing: 12) {
                            FeetStepper(label: setup.kind == .twoPutts ? "First putt" : "From the hole", feet: $setup.feet)
                            HStack(spacing: 8) {
                                ForEach([3, 6, 10, 15], id: \.self) { f in Choice(title: "\(f)", on: setup.feet == f) { withAnimation(.snappy) { setup.feet = f } } .accessibilityLabel("\(f) feet") }
                            }
                            if setup.kind == .twoPutts { FeetStepper(label: "Second putt", feet: $setup.secondFeet).padding(.top, 6) }
                        }
                    }
                    VStack(spacing: 0) {
                        row("How many") {
                            Picker("How many", selection: $setup.goes) { ForEach([1, 5, 10], id: \.self) { Text($0 == 1 ? "Just one" : "\($0) in a row").tag($0) } }
                        }
                        if setup.goes > 1 {
                            Divider()
                            row("Time for each") {
                                Picker("Time for each", selection: $setup.seconds) { ForEach([15, 20, 30, 45, 60], id: \.self) { Text("\($0) seconds").tag($0) } }
                            }
                        }
                        Divider()
                        row("Phone") {
                            Picker("Phone", selection: $setup.pocket) { ForEach(Pocket.allCases) { Text($0.title).tag($0) } }
                        }
                        Divider()
                        row("Where") {
                            Picker("Where", selection: $setup.place) { Text("Inside").tag(Place.inside); Text("Outside, with GPS").tag(Place.outside) }
                        }
                    }
                    .padding(.horizontal, 16)
                    .background(Look.card, in: .rect(cornerRadius: 20))
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 16)
            }
            .background(.white)
            .navigationTitle("Shot Lab")
            .safeAreaInset(edge: .bottom) {
                BigButton(title: "Start") { recorder.start(setup) }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.white)
            }
            .alert("Can’t record", isPresented: Binding(get: { recorder.problem != nil }, set: { if !$0 { recorder.problem = nil } })) {
                Button("OK") {}
            } message: { Text(recorder.problem ?? "") }
        }
    }

    private func row(_ title: String, @ViewBuilder _ control: () -> some View) -> some View {
        HStack {
            Text(title)
            Spacer()
            control().labelsHidden().tint(Look.dim).fixedSize()
        }
        .frame(minHeight: 50)
    }
}
