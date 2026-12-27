# How Vignette speaks: live comments

These are the words for a pin comment that goes to an agent session as it is posted, and for a
draft that waits for Send
(`docs/rules/live-comments.md`). `voice.md` has the rules, and `voice-pins.md` the rest of the pins' words.

| Where | Words |
| --- | --- |
| After a comment's time, while sending, queued, unconfirmed or failed (`CommentDeliveries.Shown.words`) | Sending to Claude; Queued for Codex; Not confirmed; Not sent |
| Under a queued, unconfirmed or failed comment's words | The reason, as Send says it (`SubmissionOutcome.reason`) |
| Under a comment that tags an agent with no session of it running (`CommentDeliveries.notRunningReason`) | Claude's session isn't running. You can send it with the rest. |
| Under a comment taken back out of a Codex queue (`CommentDeliveries.removedReason`) | It was removed from the thread's queue in Codex. |
| The row under a pin's comments while the turn an untagged comment started runs, and in VoiceOver's label for a tagged comment while its turn runs | "Claude is working", "Codex is working" or "Antigravity is working" for the agent that took the comment, beside the system's small spinner |
| The line the session gets, before its brackets (`HeldChanges.line`) | From the user: then, for each change, Pin 3: *words*; Pin 3 (reopened): *words*; Pin 3's comment now reads: *words*; Pin 3: deleted the comment "*words*".; Pin 3: resolved.; Pin 3: reopened. |
| In its brackets | From Vignette: comments on "*path*". Pin 3 (id *pin*, comment *comment*) at 42% across and 18% down. Answer on each pin with show and pins= as you handle it: a question at once, and before work that takes more than a moment, one line saying what you will do, unresolved. Resolve it when the work is done (the vignette skill's references/live-comments.md). |
