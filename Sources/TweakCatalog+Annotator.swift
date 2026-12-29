import Foundation

extension TweakCatalog {
    static let annotatorSections: [TweakSection] = [
        TweakSection("Annotator", [
            TweakGroup(nil, [
                .number("annotationMinWidth", "Min width", \.annotationMinWidth, 200...1200, step: 10, safe: 1...100_000),
                .number("annotationMinHeight", "Min height", \.annotationMinHeight, 100...900, step: 10, safe: 1...100_000),
                .number("annotationScreenInset", "Screen inset", \.annotationScreenInset, 0...200, step: 5, safe: 0...10_000),
                .number("annotationCornerRadius", "Corner radius", \.annotationCornerRadius, 0...30, safe: 0...1000),
                .number("annotationToolbarGap", "Annotator margin", \.annotationToolbarGap, 0...40, safe: 0...1000),
                // `Zoom.pulledToEdges` caps the band at half a side, so any value past a frame's own size
                // behaves the same.
                .number("zoomEdgeBandPoints", "Zoom edge band", \.zoomEdgeBandPoints, 0...400, step: 5, unit: "pt", safe: 0...2000),
                .number("zoomEdgePull", "Zoom edge pull", \.zoomEdgePull, 0...1, step: 0.05, safe: 0...1),
            ]),
            TweakGroup("Decision light", [
                .number("decisionDim", "Dimming", \.decisionDim, 0...1, step: 0.05, safe: 0...1),
                .number("decisionLightMove", "Move", \.decisionLightMove, 0...1, step: 0.05, unit: "s", safe: 0...10),
                .number("decisionLightFade", "Fade", \.decisionLightFade, 0...1, step: 0.05, unit: "s", safe: 0...10),
                .number("decisionLightGrace", "Grace", \.decisionLightGrace, 0...0.5, step: 0.02, unit: "s", safe: 0...10),
            ]),
            TweakGroup("Agent title", [
                .number("agentSenderSize", "Sender size", \.agentSenderSize, 9...20, step: 0.5, unit: "pt", safe: 1...200),
                .number("agentSenderLogoSize", "Sender logo", \.agentSenderLogoSize, 8...24, step: 0.5, unit: "pt", safe: 1...200),
                .number("agentSenderLogoGap", "Sender logo gap", \.agentSenderLogoGap, 0...16, step: 0.5, unit: "pt", safe: 0...200),
                .number("agentSenderGap", "Sender to title", \.agentSenderGap, 0...16, step: 0.5, unit: "pt", safe: 0...200),
                .number("agentTitleSize", "Title size", \.agentTitleSize, 11...32, step: 0.5, unit: "pt", safe: 1...200),
                .number("agentDescriptionSize", "Description size", \.agentDescriptionSize, 9...24, step: 0.5, unit: "pt", safe: 1...200),
                .number("agentTitleLineGap", "Line gap", \.agentTitleLineGap, 0...16, step: 0.5, unit: "pt", safe: 0...200),
                .number("agentTitleGap", "Gap to image", \.agentTitleGap, 0...40, unit: "pt", safe: 0...1000),
                .number("agentTitleMinWidth", "Narrowest wrap", \.agentTitleMinWidth, 0...600, step: 10, unit: "pt", safe: 0...10_000),
                .number("agentTitleFade", "Fade", \.agentTitleFade, 0...1, step: 0.05, unit: "s", safe: 0...60),
                .number("sentLineGap", "Sender to sent line", \.sentLineGap, 0...100, unit: "pt", safe: 0...1000),
                .number("sentLineMinWidth", "Narrowest sent line", \.sentLineMinWidth, 100...600, step: 10, unit: "pt", safe: 1...10_000),
                .number("sentLineRowGap", "Sent line's own row gap", \.sentLineRowGap, 0...24, step: 0.5, unit: "pt", safe: 0...200),
            ]),
        ]),
    ]
}
