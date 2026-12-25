extension EditorCore {
    /// What finishing the drawing does: copy it and close (Done), or hand it to an agent session (Send).
    enum Finish: Equatable { case done, send }

    /// What Return and Cmd+Return finish with. The host sets them.
    struct Finishes: Equatable {
        var returnKey = Finish.done
        var commandReturn = Finish.done
    }
}
