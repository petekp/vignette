# Who made a pin

An agent's pins, and how a pin's maker decides its colour and face. The rest of the pins' rules are in `pins.md`, which lists them.

- An agent's pins come with `pins=` on `add` and `show` (`AgentPins.swift`, format in `docs/commands.md`),
  as its marks come with `marks=`: new pins, or answers added to pins the screenshot holds as the agent's
  comments. `AgentPin.join` turns them into the pins as they will be: new ones placed in px inside
  the image and numbered from `nextPin`, answers found by number or `id` among the numbered pins.
  Each comment holds the time of the call (`Pin.Comment.at`), and the session `session=` names and
  its name, `from=` (`Pin.Comment.session` and `sessionName`, from `AgentAuthor`). A name the
  session list gives after the comments joined is given to every comment of that session that has
  none, in the stored drawing, in the editor's when it is open there, and in their undo and redo
  steps (`Drawings.name`, `EditorCore.name`), as no step of its own. A person's edit of an agent's
  comment makes it theirs, without a session. `AgentPin.problem` refuses a list
  that names a pin the drawing lacks or overflows 99, before anything is shown or written.
- Who wrote a pin's first comment is its maker (`Pin.maker`, `PinMaker`), and decides its colour
  everywhere, renderings included. A person's pin is in live ink's blue (`PinStyle.personColor`): flat, on
  cards, in flights, menus and renderings, it is the ice, `ui.inkGelLight`. `ui.personColor` stays the
  colour of the person's marks only. An agent's is in its
  brand's colour (`Agent.brandColors`), and another agent's in `ui.agentColor`.
  `MarkStyle.painting` puts the pin's colour in for its maker's, so every drawer keeps taking
  `.person` or `.agent`. On screen a pin wears what `PinFace` says, and a person's pin an
  agent answered also wears a dot, that agent's avatar (`Pin.answeringAgent`).
  Copy, Send and Stitch draw a number on every pin and no dot, so the picture matches the "Pin 3:"
  in the words beside it. A pin's row in a menu shows no dot either. A cluster keeps its numbers, in the colour of its `PinMaker(cluster:)`.
