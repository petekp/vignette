import Foundation

extension UITweaks {
    /// The annotator window's tweaks: its size, an agent's title above the image, the zoom and the
    /// decision light (`TweakCatalog+Annotator.swift`).
    struct Annotator: Decodable, Equatable {
        // Annotator window
        var annotationMinWidth = 770.0
        var annotationMinHeight = 320.0
        var annotationCornerRadius = 16.0
        var annotationToolbarGap = 9.0   // the frame to the toolbar, the toolbar to the screen's bottom, and the frame to the stack
        var annotationScreenInset = 60.0
        // An agent's title above the image (`AgentTitleView`): screen pt, the same size at any zoom
        var agentSenderSize = 12.0       // the sender's line above the title: "From <sender>"
        var agentSenderLogoSize = 13.0
        var agentSenderLogoGap = 5.0     // between the logo and the sender's words
        var agentSenderGap = 4.0         // between the sender's line and the title under it
        var agentTitleSize = 17.0
        var agentDescriptionSize = 13.0
        var agentTitleLineGap = 2.0      // between the title and the description under it
        var agentTitleGap = 10.0         // between the block and the image's frame
        var agentTitleMinWidth = 300.0   // the narrowest it wraps at: about 45 characters of the description
        var agentTitleFade = 0.15        // in after the flight lands, out as it flies home
        // The line above a picture that was sent (`SentLineView`), in the sender's sizes and the title's fade
        var sentLineGap = 24.0           // the least between the sender's words and the line on the same row
        var sentLineMinWidth = 260.0     // narrower than this beside the sender, the line takes its own row
        var sentLineRowGap = 8.0         // between the block's words and the line on its own row
        var zoomEdgeBandPoints = 250.0   // how far from each edge of the picture a zoom holds that edge
        var zoomEdgePull = 0.6           // the part of that band in which the edge is held exactly
        // The light on the picture while an option of a card's question is pointed at (`DecisionLight`)
        var decisionDim = 0.55           // how dark the rest of the picture goes
        var decisionLightMove = 0.3      // s for the lit part to move to the next option's
        var decisionLightFade = 0.2      // s for the dimming to come and go
        var decisionLightGrace = 0.1     // s off the options before the dimming clears
    }
}
