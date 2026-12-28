import SwiftUI

/// The gel's look at the top of the Comments Lab: Moonrise by name, the knobs that turn it, and how its light
/// follows the pointer.
struct PinCommentsLabKnobs: View {
    @ObservedObject private var settings = Settings.shared

    private static let light: [(name: String, ends: (low: String, high: String), setting: WritableKeyPath<UITweaks, Double>, range: ClosedRange<Double>)] = [
        ("Light lag", ("On the pointer", "Far behind"), \.inkGelLightLag, 0...2),
        ("Light sway", ("Settles", "Swings past"), \.inkGelLightSway, 0...0.8),
        ("Light from pointer", ("From one side", "All of it"), \.inkGelPointerLight, 0...1),
    ]
    private static let shipped = UITweaks()

    private var isMoonrise: Bool {
        GelKnob.allCases.allSatisfy { $0.tweak.isDefault(in: settings.data.ui) }
            && Self.light.allSatisfy { settings.data.ui[keyPath: $0.setting] == Self.shipped[keyPath: $0.setting] }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Moonrise").font(.headline)
                Button("Reset") {
                    settings.update { data in
                        GelKnob.allCases.forEach { $0.tweak.reset(&data.ui) }
                        Self.light.forEach { data.ui[keyPath: $0.setting] = Self.shipped[keyPath: $0.setting] }
                    }
                }
                .controlSize(.small)
                .disabled(isMoonrise)
                .help(isMoonrise ? "The gel as it ships" : "Put every knob back where it ships")
            }
            .frame(width: 90, alignment: .leading)
            VStack(spacing: 8) {
                HStack(spacing: 20) {
                    ForEach(GelKnob.allCases, id: \.self) { slider($0.name, $0.ends, $0.setting, -1...1) }
                }
                HStack(spacing: 20) {
                    ForEach(Self.light, id: \.name) { slider($0.name, $0.ends, $0.setting, $0.range) }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private func slider(_ name: String, _ ends: (low: String, high: String), _ setting: WritableKeyPath<UITweaks, Double>,
                        _ range: ClosedRange<Double>) -> some View {
        VStack(spacing: 0) {
            Text(name).font(.callout)
            Slider(value: Binding(get: { settings.data.ui[keyPath: setting] },
                                  set: { turned in settings.update { $0.ui[keyPath: setting] = (turned / 0.05).rounded() * 0.05 } }),
                   in: range)
                .controlSize(.small)
                .labelsHidden()
                .accessibilityLabel(name)
            HStack {
                Text(ends.low)
                Spacer(minLength: 4)
                Text(ends.high)
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }
}
