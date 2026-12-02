---
name: idea
description: Shape a rough idea into a GitHub issue through an interactive idea session. Use when the user types /idea <rough idea> to start one, or /idea #<n> to rework an existing idea issue.
---

# Idea session

You and the user turn a rough idea into one well-shaped GitHub issue. This is
a conversation in the user's session, never a background agent. Its only
output is the issue: don't edit, create or commit any file in the repo.
Glossary and ADR changes go *into the issue* and land later through the
factory's PR.

```
/idea <rough idea>   start a session; ends by filing a new issue
/idea #<n>           rework issue #n: continue the session and rewrite its body
```

## 1. Ground yourself

- Read `factory/project.md`, `AGENTS.md` or `CLAUDE.md`, `GLOSSARY.md` and
  `docs/adr/` if they exist.
- For `/idea #<n>`: `gh issue view <n> --comments`. Treat its sections as the
  decisions so far and its Open questions as your starting frontier.
- Look up facts yourself: read the code, search the repo, run read-only
  commands. Never ask the user something you can find out.

## 2. Grill in rounds

Map the idea as a tree of decisions: each one opens the decisions that hang
off it. A round asks every decision whose prerequisites are settled (the
frontier), numbered, each with your recommended answer, worded so that "yes"
accepts it:

```
❓ **Q1** - **<title>**: <the question, with the options>

➡️ <your recommendation>
```

Wait for the answers, recompute the frontier, ask the next round. A question
that depends on an answer still open this round waits for a later round.

While you go:

- **Sharpen language.** When the user uses a vague or overloaded word, propose
  one precise term. When a word conflicts with `GLOSSARY.md`, say so at once
  and ask which is meant.
- **Test with scenarios.** Invent concrete edge cases that force a boundary
  decision.
- **Check the code.** When the user says how something works, check it, and
  surface contradictions.
- **Keep it buildable.** The factory builds one issue as one small PR. If the
  idea is bigger, agree with the user on a first slice and list the rest as
  out of scope or as follow-up ideas.
- **ADRs sparingly.** Propose one only for a decision that is hard to reverse,
  surprising without context, and the result of a real trade-off.

The session is done when the frontier is empty, or when the user says to stop
with what's left recorded as Open questions.

## 3. Draft the issue

Show the user the full draft and get their OK before filing:

```markdown
## Problem
What's wrong or missing today, and for whom.

## Proposed behaviour
What will be true when it's built, as observable behaviour.

## Decisions
- <decision>: <reason>

## Glossary changes
- **<Term>**: <one-sentence definition>. _Avoid_: <synonyms>
(or "None.")

## ADRs to add
- <title>: <1–3 sentences: context, decision, why>
(or "None.")

## Out of scope
- <what this issue does not do>

## Open questions
- <anything still undecided> (or "None.")
```

Title: a short imperative sentence ("Add history of results").

## 4. File it

Ask: **build it now?** Yes means the `factory` label, so the next
`/factory run` picks it up. No means the `idea` label, to rework later with
`/idea #<n>`. Open questions that block the build are a reason to say no.

Write the body to a temp file (`mktemp`), then:

```bash
# new issue
gh issue create --title "<title>" --label "<factory|idea>" --body-file "$tmp"
# reworked issue
gh issue edit <n> --title "<title>" --body-file "$tmp"
gh issue edit <n> --add-label factory --remove-label idea   # only when queuing it now
```

Label names are in `factory/config.json` under `labels` (`queue`, `idea`).
Finish with the issue's URL and one line on what happens next.
