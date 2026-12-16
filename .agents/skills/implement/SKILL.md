---
name: implement
description: "Implement a piece of work based on a ticket or a handoff document."
disable-model-invocation: true
---

Implement the work described by the user.
If the user passes a ticket reference, fetch it (and its spec, if any) from the issue tracker, and assign the ticket to yourself.
If the user provides a handoff document, read it carefully.
If the reference is ambiguous, ask.

Make a short summary of the work to be done before starting implementation.
Use the "ponytail", "rust-skills" and "tdd" skills for this project.

Once finished, commit your work to the current branch.
If the work was based on a ticket, update the ticket with a summary of the changes and mark it as resolved.
Amend the spec (local and remote) the ticket was based on, if applicable, to reflect the changes made during implementation, and anything that furute tickets should know about.
If any risks or open questions arose during implementation, document them in docs/future-work.md along with the trigger that would require revisiting them.
