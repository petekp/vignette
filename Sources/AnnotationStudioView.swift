import SwiftUI

/// The Annotation Studio's window: the stage and its controls, beside the sliders that act on what the stage shows.
struct AnnotationStudioView: View {
    static let size = CGSize(width: 1200, height: 700)

    @ObservedObject var model: AnnotationStudioModel
    let playhead: AnnotationStudioPlayhead
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                AnnotationStudioCanvas(stage: model.stage)
                    .frame(width: AnnotationStudioStage.size.width, height: AnnotationStudioStage.size.height)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                finishes
                AnnotationStudioTransport(model: model, playhead: playhead)
                choices
                Spacer(minLength: 0)
            }
            .frame(width: AnnotationStudioStage.size.width)
            .padding(14)
            Divider()
            sliders
        }
        .frame(minWidth: Self.size.width, minHeight: 620)
    }

    private var finishes: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Finish", selection: $model.scene.finish) {
                ForEach(CommentFinish.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            Text(AnnotationStudioStage.isStill(model.scene) ? model.scene.finish.stillSummary : model.scene.finish.summary)
                .font(.callout).foregroundStyle(.secondary)
                .lineLimit(2, reservesSpace: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var choices: some View {
        HStack(spacing: 16) {
            Picker("Comment on", selection: $model.scene.hasArea) {
                Text("A point").tag(false)
                Text("An area").tag(true)
            }
            .fixedSize()
            Picker("Page", selection: $model.scene.isDark) {
                Text("Light").tag(false)
                Text("Dark").tag(true)
            }
            .fixedSize()
            Toggle("Reduce Motion", isOn: $model.scene.isStill)
                .disabled(settings.motionScale == 0)
                .help(settings.motionScale == 0 ? "Motion is off on this Mac or in Tweaks." : "Show how it finishes with Reduce Motion on")
            Spacer(minLength: 0)
        }
        .pickerStyle(.segmented)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var sliders: some View {
        let section = TweakCatalog.commentTweaks(for: model.scene)
        return Form {
            TweakGroups(section: section, ui: settings.data.ui)
            Section {
                Button("Reset these to their defaults") {
                    settings.update { data in section.tweaks.forEach { $0.reset(&data.ui) } }
                }
                .disabled(section.tweaks.allSatisfy { $0.isDefault(in: settings.data.ui) })
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 380)
    }
}

/// The comment's life as a slider, the stages to go to, and what plays.
private struct AnnotationStudioTransport: View {
    @ObservedObject var model: AnnotationStudioModel
    @ObservedObject var playhead: AnnotationStudioPlayhead

    var body: some View {
        let life = model.life
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                let current = life.stage(at: playhead.shown)
                ForEach(AnnotationStudioLife.Stage.allCases) { stage in
                    Button(stage.label) { model.go(to: stage) }
                        .tint(stage == current ? Color.accentColor : nil)
                        .buttonStyle(.bordered)
                        .help("Play from here")
                }
                Spacer()
                Text(String(format: "%.2f s", playhead.shown)).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: Binding(get: { min(playhead.shown, life.length) }, set: { model.hold(at: $0) }), in: 0...life.length)
                .accessibilityLabel("Moment")
            HStack(spacing: 12) {
                Button(model.isHeld ? "Play" : "Hold", action: model.holdOrPlay).frame(minWidth: 50)
                Button("Replay", action: model.replay).keyboardShortcut(.defaultAction)
                Picker("Speed", selection: $model.speed) {
                    Text("1×").tag(1.0)
                    Text("½").tag(0.5)
                    Text("¼").tag(0.25)
                    Text("⅒").tag(0.1)
                }
                .pickerStyle(.segmented).fixedSize()
                Picker("Repeat", selection: $model.repeats) {
                    Text("Off").tag(AnnotationStudioModel.Repeats.nothing)
                    Text("Finish").tag(AnnotationStudioModel.Repeats.finish)
                    Text("All").tag(AnnotationStudioModel.Repeats.all)
                }
                .pickerStyle(.segmented).fixedSize()
                Spacer(minLength: 0)
            }
        }
    }
}

private struct AnnotationStudioCanvas: NSViewRepresentable {
    let stage: AnnotationStudioStage

    func makeNSView(context: Context) -> AnnotationStudioStage { stage }
    func updateNSView(_ stage: AnnotationStudioStage, context: Context) {}
}

extension TweakCatalog {
    /// The rows that change what the Annotation Studio's stage shows with `scene` on it, from the panel's own sections.
    static func commentTweaks(for scene: AnnotationStudioStage.Scene) -> TweakSection {
        let specs = Dictionary(sections.flatMap(\.tweaks).map { ($0.key, $0) }) { first, _ in first }
        func group(_ title: String, _ keys: [String]) -> TweakGroup { TweakGroup(title, keys.compactMap { specs[$0] }) }
        let edge = scene.isDark ? ["inkGelCore", "pinGelEdge"] : ["inkGelDeep", "inkGelDeepEdge", "inkGelSheathDepth"]
        let resolved = scene.finish == .newTint ? ["pinResolvedColor"] + (scene.isDark ? [] : ["pinGelDeep"]) : []
        return TweakSection("Live comment", [
            group("Light", ["inkGelSheen", "inkGelHighlightSharpness", "inkGelPointerLight", "inkGelPointerHeight", "inkGelLightAngle", "inkGelLightHeight",
                            "inkGelShimmer", "inkGelShimmerLength", "inkGelShimmerSpeed", "inkGelWander", "inkGelMotion"]),
            group("Thinking light", ["thinkingBrightness", "thinkingLength", "thinkingWidth", "thinkingGlow", "thinkingRimBrightness"]),
            group("Gel", resolved + ["inkGelLight"] + edge + ["inkGelGlow", "inkGelBloom", "inkGelGlowRadius", "inkGelGlowFalloff", "inkGelShadow",
                                                              "pinGelBevel", "pinGelDome", "pinGelShade", "pinGelBorder", "pinGelBorderOpacity"]),
            group("Pin", ["pinSize", "pinBloomDuration", "pinBloomFrom"] + (scene.hasArea ? ["pinGelRod"] : [])
                + ["pinNumberSize", "pinNumberWeight", "pinGelFaceShadow", "pinGelFaceShadowRadius"]),
            group("Dimming while you place it", [scene.isDark ? "liveInkVeilDark" : "liveInkVeilLight", "liveInkVeilFade", "liveInkVeilLift"]),
        ])
    }
}
