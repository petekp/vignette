# Is Vignette running

`open -g vignette://help` logs one `[help]` line per command and one `[help] ok` line; nothing
within a second means it was not running, and `open` is starting it.

`open -g "vignette://state?tag=<id>"` logs one `[state] {json}` line carrying your tag, with the
watch folder, the stack, and what is in the editor.
