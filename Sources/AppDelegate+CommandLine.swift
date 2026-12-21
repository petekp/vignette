import Foundation

extension AppDelegate {
    /// The skill's scripts/reply runs this binary as `<executable> reply …`, and scripts/push as
    /// `<executable> push …` for a push that asks a question. Each answers and exits here, before an
    /// NSApplication exists, so it never starts the app. Any other arguments return, and the app starts.
    static func runCommand(_ arguments: ArraySlice<String>) {
        switch arguments.first {
        case "reply": ReplyCommand.run(Array(arguments.dropFirst()))
        case "push": PushCommand.run(Array(arguments.dropFirst()))
        default: return
        }
    }
}
