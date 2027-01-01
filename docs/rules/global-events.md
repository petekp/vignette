# Global events

- `GlobalEvents` is the only code that calls `NSEvent.addGlobalMonitorForEvents`. Everything else that listens to
  other apps asks `GlobalEvents.shared.add`, and ends it with `GlobalEvents.shared.remove`, never with
  `NSEvent.removeMonitor`. Event taps are not monitors and stay with their owners.
- After some orders of adding and removing global monitors, macOS gives the app no more global events until it is
  started again: no press outside, no double tap. New monitors for the same events hear nothing either. It was
  measured in VMs on macOS 15.7 and 27.3, where Vignette met it after one to three live comments. A program with
  AppKit alone shows it on 27.3: two monitors, for left press with key and for left press with right press, added, and
  removed in that order, three times. Removed in the reverse order, they do no harm. With nothing else on, only pairs
  that share an event did it. One pair that shares none did it beside two other monitors that shared events with the
  first.
- So `GlobalEvents` holds two monitors that share no event, and takes the old one away before it adds the new. The one
  for presses, releases and modifier keys is always on: a lost release would leave a key or a button held. The other
  hears whatever else is wanted now, and is made again when that changes. Pointer moves are not in the first, since
  hearing every move in every app took about 5 % of a core with nothing of Vignette on the screen.
- `GlobalEvents` makes the `NSApplication` before its first monitor. A monitor made earlier gets the connection to the
  window server that the app's windows then use, and macOS closes that connection when the monitor is removed: the
  window list no longer knows the windows. Measured on macOS 27.2 with a program of AppKit alone. The app always has
  its `NSApplication` by then, but a unit test may not.
- `KeyMonitors.remakeAll()` makes both monitors and the live ink chord's event tap again. It runs when Accessibility
  is granted while something waits for it, and each new `KeyMonitors` makes both monitors again. Where the permission
  is optional, from macOS 27.3, nothing waits for it, and it runs whenever the permission is given, taken away, or
  given for more or fewer apps (`KeyMonitors.watchGrant`). On earlier versions nothing calls it when Accessibility is
  taken away and given back, and whether it helps then is not measured. The other taps are made
  for one hold, one veil or one opening of the editor. Whether it brings back an app that macOS has already stopped
  giving events is not measured.
