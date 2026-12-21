# Ask the user to choose

When you need the user to pick between options they can see, ask on the card instead of in your
session. `--decision` takes a JSON file's path, or the JSON itself. The editor shows the question
beside the image, numbers each option on the marks it links, and the user picks one. They can also
draw, pin comments and type a message, and Send brings it all back to you in one line.

```json
{"id": "flip-style", "prompt": "Which flip style should the card use?",
 "options": [{"id": "pill", "title": "Pill with an arrow", "marks": [0], "recommended": true},
             {"id": "corner", "title": "Folded corner", "detail": "Takes 12 px from the title", "marks": [1]},
             {"id": "none", "title": "Delete all 14", "risk": "destructive"}]}
```

- On an image you push: `sh "<this skill's folder>/scripts/push" add --agent claude --file <image>
  --marks <marks> --decision <json>`. On a reply drawn with marks: `scripts/reply --ticket …
  --marks … --decision <json>`. In a live ink answer,
  put the same object in the answer's JSON as `"decision"`; an answer may then carry six marks.
- 2 to 6 options. `id`s are `a-z`, `0-9` and `-`, and come back in the line you get. An option's
  `marks` are indexes into the marks you send with it, counted from 0; an option may have none.
- `title` is at most 48 characters, `detail` one line of 140, `prompt` 300. Longer text is cut at a
  word, and the JSON line names it under `cut`. A wrong shape is refused with exit 1 and an `error`
  that says what to fix.
- `"recommended": true` marks your pick; the user still picks. `"risk": "destructive"` is for an
  option that can't be undone: it shows red and goes only by a click, once.
- Your `say`, in a live ink answer that asks, shows above the question instead of on the picture.
  An answer's `actions` still work: Vignette asks them as a decision with your `say` as its question.
- `push add --decision` waits for the card, about a second, and prints one JSON line:
  `accepted` (exit 0), `refused` (exit 2), `unconfirmed` (exit 3) or `error` (exit 1, nothing sent).

The user's answer arrives like any drawing they send, with the pick first and its ids in the note:

```text
From the user: Picked "Pill with an arrow" for "Which flip style should the card use?". in brand blue. Pin 1: too much padding. [From Vignette: "<folder>/image.png". Decision "flip-style": picked "pill". …]
```

A later answer from the same card says `This replaces the answer "corner" sent 4 minutes ago.`
