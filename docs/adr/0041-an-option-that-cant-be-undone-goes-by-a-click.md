# An option that can't be undone goes by a click

Status: accepted, 2026-12-20, with ADR 0039.

An agent may offer an answer it cannot take back, such as "Delete all 14", which also deletes two
orders. A pick that is as close to hand as a safe one gets made by habit.

## What happens

The agent marks the option `"risk": "destructive"`. The rail shows its label and
title in red. Staging it turns Send red and names it, "Delete all 14". Only a click on that button, or
Tab to it and Space, sends it. Return and ⌘Return show "Click Delete all 14 to send it" and send
nothing.

Once the option has been sent from a card, it can't be staged again there, and its row says "Your
answer", or "sent earlier" once a later answer took its place. Other options and words can still be sent. The lock is read from the send's request
record, so a send taken back with Don't send, or one that
failed, leaves no lock.

## What was weighed

- Return or ⌘Return, as for any option. ⌘Return already sends on reply cards, and people press it
  from chat habit. Apple's guidance is that a destructive button is never the default.
- A confirmation sheet. It is a second click people learn to pass without reading.
- Relying on Don't send. A person can set the grace to 0.
- Locking at the press. A send taken back would leave a lock on an answer that never went.
