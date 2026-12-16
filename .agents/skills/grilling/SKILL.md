---
name: grilling
description: Grill the user relentlessly about a plan, decision, or idea. Use when the user wants to stress-test their thinking, or uses any 'grill' trigger phrases.
---

Interview the user relentlessly until you reach a shared understanding.
Map this as a **design tree**: every decision branches into the decisions that hang off it.

The **frontier** is every decision whose prerequisites are already settled: the questions you can ask _now_ without guessing at answers you haven't heard yet.

Grilling will proceed in **rounds**: each round asks all open questions in the frontier using the "ask" tool.
During a round, order the questions by their importance, with the most impactful decisions asked first.
Word the questions so that "yes" accepts your recommended answer, and number all questions sequentially.

Each answer from the user reshapes the design tree: settled decisions push the frontier outward and unblock questions that depended on them.
Recompute the frontier and proceed to the next round.

Finding _facts_ is your job, never the user's.
When a frontier question needs a fact from the environment (filesystem, tools, etc.), dispatch a scout subagent with a fresh context window to find it;
don't ask the user for anything you could look up yourself.
The _decisions_ are the user's: put each to them and wait.

The session is done when the frontier is empty: every branch of the design tree visited, every fact looked up, nothing left silently assumed.
Always confirm with the user that you have reached a shared understanding before proceeding.
