import SwiftUI

/// The colours and shapes of Strokes Gained: plain white, one green.
enum Look {
    static let green = Color(red: 0x1E / 255, green: 0x7B / 255, blue: 0x3C / 255)
    static let orange = Color(red: 0xE8 / 255, green: 0x77 / 255, blue: 0x2E / 255)
    static let ink = Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255)
    static let dim = Color(red: 0x63 / 255, green: 0x63 / 255, blue: 0x66 / 255)
    static let card = Color(red: 0xF5 / 255, green: 0xF5 / 255, blue: 0xF8 / 255)
    static let well = Color(red: 0xEA / 255, green: 0xF5 / 255, blue: 0xED / 255)
    static let line = Color(red: 0xE5 / 255, green: 0xE5 / 255, blue: 0xEA / 255)
    static let radius: CGFloat = 14
}

struct BigButton: View {
    let title: String
    var filled = true
    var danger = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 54)
                .foregroundStyle(filled ? .white : danger ? .red : Look.ink)
                .background(filled ? Look.green : Look.card, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}

/// One of a row of choices, green when it's the one.
struct Choice: View {
    let title: String
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            action()
        } label: {
            Text(title)
                .font(.body.weight(on ? .semibold : .regular))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(on ? .white : Look.ink)
                .frame(maxWidth: .infinity, minHeight: 46)
                .padding(.horizontal, 6)
                .background(on ? Look.green : Look.card, in: .rect(cornerRadius: Look.radius))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// − 6 ft +
struct FeetStepper: View {
    let label: String
    @Binding var feet: Int

    var body: some View {
        HStack {
            step("minus", "One foot shorter", -1).disabled(feet <= 1)
            Spacer()
            VStack(spacing: 0) {
                Text("\(feet) ft").font(.title.weight(.bold)).monospacedDigit().contentTransition(.numericText())
                Text(label).font(.footnote).foregroundStyle(Look.dim)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            step("plus", "One foot longer", 1).disabled(feet >= 90)
        }
    }

    private func step(_ symbol: String, _ name: String, _ by: Int) -> some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(.snappy) { feet = min(90, max(1, feet + by)) }
        } label: {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .frame(width: 52, height: 48)
                .background(Look.card, in: .rect(cornerRadius: Look.radius))
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(name)
    }
}
