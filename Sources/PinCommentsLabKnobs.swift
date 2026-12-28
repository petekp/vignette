import SwiftUI

/// The gel's look at the top of the Comments Lab: Moonrise by name, and the knobs that turn it.
struct PinCommentsLabKnobs: View {
    @ObservedObject private var settings = Settings.shared

    private var isMoonrise: Bool { GelKnob.allCases.allSatisfy { $0.tweak.isDefault(in: settings.data.ui) } }

    var body: some View {
        HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Moonrise").font(.headline)
                Button("Reset") {
                    settings.update { data in GelKnob.allCases.forEach { $0.tweak.reset(&data.ui) } }
                }
                .controlSize(.small)
                .disabled(isMoonrise)
                .help(isMoonrise ? "The gel as it ships" : "Put every knob back where it ships")
            }
            .frame(width: 90, alignment: .leading)
            ForEach(GelKnob.allCases, id: \.self) { knob in
                VStack(spacing: 0) {
                    Text(knob.name).font(.callout)
                    Slider(value: Binding(get: { settings.data.ui[keyPath: knob.setting] },
                                          set: { turned in settings.update { $0.ui[keyPath: knob.setting] = (turned / 0.05).rounded() * 0.05 } }),
                           in: -1...1)
                        .controlSize(.small)
                        .labelsHidden()
                        .accessibilityLabel(knob.name)
                    HStack {
                        Text(knob.ends.low)
                        Spacer(minLength: 4)
                        Text(knob.ends.high)
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}
