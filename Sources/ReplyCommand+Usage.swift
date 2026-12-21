import Foundation

extension ReplyCommand {
    static let usage = """
    usage: reply --ticket <ticket.json> --marks <marks.json> [--image <your image>] [--decision <decision.json>] [--title <text>] [--description <text>]
           reply --ticket <ticket.json> --comments <comments.json> [--resolve <pins>] [--marks <marks.json>] [--title <text>] [--description <text>]
           reply --ticket <ticket.json> --answer <answer.json>
           reply --ticket <ticket.json> --retry <bundle folder>

    Answers a Vignette screenshot request with a drawing of your own. Vignette sends a message
    containing "From Vignette:" that names the ticket.json, or an image with one beside it.
    The marks arrive on a new card the person can edit like their own drawing.

    The marks file is a JSON array. Every number is a fraction of the image: x,y is a shape's
    top-left corner or an arrow's tail, w,h its size, x2,y2 an arrow's head.

        [{"type": "ellipse",   "x": 0.12, "y": 0.30, "w": 0.20, "h": 0.10},
         {"type": "arrow",     "x": 0.50, "y": 0.50, "x2": 0.70, "y2": 0.60},
         {"type": "rectangle", "x": 0.10, "y": 0.10, "w": 0.30, "h": 0.20},
         {"type": "text",      "x": 0.10, "y": 0.80, "w": 0.50, "text": "This header should not scroll"}]

    At most \(AgentMark.maxCount) marks. They are drawn in the agent's colour, so the person can tell them from
    their own. Without --image the marks go on the picture you were sent. With it they go on yours, sent as a PNG of at most \(ReplyProtocol.maxImageBytes / 1_048_576) MB, and
    the marks may be an empty array. A JPEG or any other image macOS reads is converted.

    --comments answers the user's pins, which the message cites as "Pin 3: …". It is a JSON object,
    or a file holding one, with each key a pin's number or its id from the pins.json beside the
    image, and each value your answer to that pin:

        {"3": "Widened the shimmer band to 40% of the row", "5": "Fixed; it was the cache key"}

    Your answers join the user's pins on the new card, each one under the user's words, so answer
    there rather than drawing a note beside a pin. At most \(ReplyProtocol.maxComments) answers, one per pin, each at most
    \(MarkFields.maxTextLength) characters. Not with --image or --answer.

    --resolve marks pins done, by number or id, separated by commas: --resolve 3,5. Each pin it names
    needs your answer in --comments saying what you did. A resolved pin turns grey and leaves the
    next Send. Resolve only a pin whose ask you finished; the person can reopen it.

    --title and --description say what your reply shows. The editor shows the title above the
    image and the description under it, so you can say what the picture is without drawing it on.
    At most \(AgentTitle.maxTitle) and \(AgentTitle.maxDescription) characters, on one line each; longer text is cut at a
    word, and the JSON line names what was cut under "cut". Neither goes with --answer.

    --decision asks the person a question beside your card, with 2 to \(Decision.maxOptions) options to pick from.
    They pick one, may draw and write as well, and Send brings the pick back to you in one line:

        {"id": "flip-style", "prompt": "Which flip style should the card use?",
         "options": [{"id": "pill", "title": "Pill with an arrow", "marks": [0], "recommended": true},
                     {"id": "corner", "title": "Folded corner", "marks": [1]},
                     {"id": "none", "title": "Delete all 14", "risk": "destructive"}]}

    Ids are a-z, 0-9 and -, and come back in the line you get. An option's "marks" are indexes into
    --marks, which the card numbers with the option. "detail" adds one line under a title.
    "recommended" marks your pick. "risk": "destructive" is for an option that can't be undone: the
    person must click it to send it. A title over \(Decision.maxTitle) characters, a detail over \(Decision.maxDetail) or a prompt over
    \(Decision.maxPrompt) is cut and named under "cut". An answer carries its decision inside it, as "decision",
    with up to \(Decision.maxAnswerMarks) marks.

    A request drawn with live ink says so, and --answer turns your answer into a card from you.
    The card is a picture of the window taken after your change, with your words in its corner.
    Each mark circles or points at the words it names in that picture, so name words that are on
    screen after your change. At most \(LiveAnswer.maxMarks) marks, each label one to four words.
    A mark's "box", [x, y, w, h] in fractions of the picture you were sent, is used when its words
    are not found, so give one with a number or a price, which the capture can misread. When
    Vignette cannot capture the window, the card is the picture you were sent, with your words and
    the marks that have a box.

        {"say": "Moved the dates under the title and made them smaller.",
         "marks": [{"kind": "circle", "words": "October 12 to 18", "label": "moved"},
                   {"kind": "arrow", "words": "A week in Tuscany"}]}

    With --answer it waits until the card is made, about a second. "notDrawn" then lists each mark
    whose words were not found. The card leaves those marks out, so say those findings in your own
    words in your session.

    Prints one JSON line and exits 0 accepted, 1 not sent, 2 refused, or 3 unconfirmed. Not sent
    means an argument, a file or a mark is wrong, and "error" says which. Unconfirmed means
    Vignette never answered: the reply may or may not have arrived, so do not send a new one.
    Retry that exact reply instead, which can never make a second card. A retry that exits 1 sent
    nothing, but the first attempt may still have arrived, so do not send a new reply then either.
    """
}
