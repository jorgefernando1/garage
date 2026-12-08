# Garage

A Kit that turns rough ideas into shaped GitHub issues, and labeled issues into
pull requests, with Claude Code agents. You stay the one who merges.

```mermaid
flowchart LR
    idea["/garage idea &lt;rough idea&gt;"] -->|"shape now: grilling session"| queued["issue labeled garage (queued)"]
    idea -->|"shape later"| rough["issue labeled garage:rough-idea"]
    rough -->|"/garage idea #n"| queued

    queued -->|"/garage run"| intake
    intake --> spec --> build --> gate --> review --> handed["PR handed over"]
    gate -->|"FAIL"| build
    review -->|"CHANGES (max 3 Rounds)"| build

    intake -->|"NEEDS-INFO"| info["questions on the issue"]
    info -->|"/garage feedback n text: issue reshaped"| intake
    intake -->|"REJECT"| rejected["reason on the issue"]

    handed -->|"merge the PR"| done([merged])
    handed -->|"PR review, then /garage run"| build
```

Words used here are defined in [GLOSSARY.md](GLOSSARY.md).

## Install into a Project

Needs Ruby 3.2+ (stdlib only), `git`, an authenticated `gh` with write access to
the Project's GitHub repo, and Claude Code.

```bash
bin/install ~/Projects/my-app          # copy the Kit, write starter files, create labels
cd ~/Projects/my-app && claude         # then, in Claude Code:
/garage setup                         # fill checks.sh and project.md, verify, commit
```

Push the install to the default branch before the first run: Jobs branch from
`origin/<base_branch>`.

## Use it

```
/garage idea <rough idea>   shape an idea into an issue, now or later
/garage idea #<n>           shape an issue further and rewrite its body
/garage run                 build queued issues, one Job at a time
/garage run <n>             build issue #n now
/garage status              what runs, what waits on you
/garage bot-install         set up the optional Bot and check its token
/garage feedback <n> <text> send a needs-info, handed-over or needs-human Job back for another run
/garage reject <n> <reason> drop a Job that waits on a person
```

A finished Job is a **ready PR labeled `garage:review-me`**. Merge it to
accept it. To ask for changes, submit a PR review with comments (GitHub
doesn't let you "Request changes" on your own PR, and without a Bot the garage
opens PRs as you, so a "Comment" review is the way), then run `/garage run`.

When intake needs more, the Job waits in **needs-info** with its questions on
the issue. Answer with `/garage feedback <n> <text>`: your words are posted on
the issue as a bot comment marked `<!-- garage-feedback -->`, shown to the
agents as "Operator feedback via /garage", and the Job goes back to intake.
After such a rework intake rewrites the issue body (the **Reshaped issue**); the
earlier versions stay in `garage/jobs/<id>/` as `issue-v<k>.md`.

## Update a Project

```bash
bin/install --update ~/Projects/my-app
```

Overwrites the Kit-owned files (skills, agents, `garage/bin`, `garage/lib`),
adds new settings to `garage/config.json` with their defaults, and records the
Kit commit in `garage/.kit-version`. It never touches `garage/checks.sh`,
`garage/project.md` or your config values, and leaves the changes uncommitted
for you to review. Put Project-specific knowledge in `garage/project.md`, never
in a Kit-owned file: see [ADR 0001](docs/adr/0001-kit-and-project-owned-files.md).

## Configure

`garage/config.json` in the Project. Defaults:

| Setting | Default |
|---|---|
| `models` | intake, spec-writer, builder: `sonnet` |
| `reviewers.code` | always; `haiku` for low risk, `sonnet` for medium and high |
| `reviewers.security` | when intake flags `security`; `sonnet` |
| `max_rounds` | 3 |
| `protected_paths` | `garage/checks.sh`, `garage/config.json` |
| `bot` | unset, meaning the garage acts as the `gh` login; otherwise the separate account it acts as, never trusted |
| `operators` | unset, meaning the `gh` login; logins whose comments and PR reviews count |

`reviewers` is replaced as a whole, so removing one sticks. A new reviewer
needs a `.claude/agents/reviewer-<name>.md` and a `when` that is `always` or a
surface intake can flag.

### Bot (optional)

By default the garage acts as your own `gh` login: its commits, pushes, PRs and
comments are yours. To have it act as a separate GitHub account instead:

1. In Claude Code, run `/garage bot-install`. It prints the steps (create the
   account, add it as a collaborator with write access, create a repo-scoped
   token, save it to `~/.config/garage/token` with `chmod 600`, or to the path
   in `GARAGE_BOT_TOKEN_FILE`) and checks the token. The agent never sees the
   token value.
2. Set `bot` to the account's login in `garage/config.json`, and list your own
   login in `operators` so your comments and PR reviews still count.

Every `gh` call and the builder's `git commit` and `git push` then go through
`garage/bin/as-bot`, which uses the token and authors commits as the bot
(the commit email is looked up from the token, so the Kit bakes in no address;
`GARAGE_BOT_NAME` and `GARAGE_BOT_EMAIL` override the identity). The token stays
per machine and outside the repo. The Bot is all or nothing: once `bot` is set,
a missing or broken token stops the garage with an error and it never falls back
to your account. Unset `bot` to go back to acting as yourself.

Trust comes from `operators`, and the `bot` is never trusted even when listed
there. The one exception is its `<!-- garage-feedback -->` comments, which carry
your words from `/garage feedback`: see [ADR 0002](docs/adr/0002-trust-from-configured-operators.md).

## Dashboard

`garage/dashboard.html` shows the Jobs as a read-only board, one column per
stage, refreshed every 5 seconds. Serve `garage/` from the Project root with
Python 3, then open http://localhost:8000/dashboard.html:

```bash
cd garage && python3 -m http.server 8000 --bind 127.0.0.1
```

## Layout

```
kit/        Kit-owned files, copied into each Project at the same paths
project/    Project-owned starter files, written once at install
lib/        the installer and the dummy-Project tooling (dev.rb)
dummy/      fixture for bin/dev: a tiny app, its checks, and the scenarios
dev.json    dev settings (dev.local.json overrides them per machine)
.claude/, garage/   this repo's own installed copy of the Kit (bin/install --update .)
docs/adr/   decisions worth keeping
bin/        install, test, dev
test/       Minitest; bin/test runs it
```

## Develop

```bash
bin/test
```

The tests drive the real scripts against temporary git repos with a fake GitHub.

### The garage develops itself

This repo is its own Project: `.claude/` and `garage/` at the root are an
installed copy of `kit/`. To change the garage, file an idea and let it run:

```
/garage idea add a gate-fail scenario     # in Claude Code, here: shapes it into an issue
/garage run <n>                           # a Job: branch, worktree, build, review, PR
```

`garage/project.md` tells the builder the rest: write the test first for Ruby
changes, run `bin/install --update .` after touching `kit/` (a test fails
otherwise), and for skill, agent or template changes run `bin/dev verify`, then
put its evidence in the PR. You review and merge.

```mermaid
flowchart TD
    A["/garage idea, then /garage run n (in this repo)"] --> B["Job: branch + worktree + draft PR"]
    B --> C["builder edits kit/, bin/test"]
    C --> D{"prompt change?"}
    D -->|"no"| H
    D -->|"yes"| E["bin/dev verify"]
    E --> F["installation of this branch in the dummy repo on GitHub"]
    F --> G["each scenario: file issue, claude -p '/garage run n', check the Job's final stage"]
    G -->|"a scenario fails"| C
    G -->|"all pass"| H["PR body carries tmp/verify/NAME.md as evidence; dummy issues, PRs, labels, branches cleaned"]
    H --> I["you review and merge"]
```

### The dummy Project

`bin/test` covers the Ruby scripts. The skills and agents
(`kit/.claude/skills/garage/SKILL.md`, `kit/.claude/agents/*.md`) only run in a
real Claude Code session inside an installed Project, so `bin/dev` builds a
throwaway one on GitHub. The installation is a build output of this repo: never
edited, never copied back.

**Settings.** `dev.json` (committed) has the defaults: how the dummy's
installation is configured (cheap `haiku` models), which scenarios `verify`
runs, its timeout and the flags for the headless session. `dev.local.json`
(gitignored, per machine) overrides it and is where you say where the dummy is:

```json
{ "dummy_remote": "https://github.com/you/garage-dummy", "dummy_path": "../garage-dummy" }
```

Both are read from the main checkout, so a Job's worktree sees them too.
`bin/dev` clones `dummy_remote` into `dummy_path` the first time. Without a
remote, `bin/dev init` makes a local bare origin: enough to check the install,
not to run Jobs.

**Layout.** One dummy repo holds one orphan branch per installation, checked
out as a worktree under `<dummy>/installations/<name>`. Each is a complete
Project seeded from `dummy/` (a small Calculator app, `garage/checks.sh`,
`garage/project.md`). Its `base_branch` is its own name, and it gets its own
labels (`<name>:garage`, `<name>:review-me`, ...), so installations never see
each other's issues. The name is the current branch. Its git identity is set
locally and `bot` is unset, so nothing of yours is baked in.

```mermaid
flowchart LR
    subgraph dummy["dummy repo on GitHub (one, shared)"]
        main["master: README only"]
        a["feat-power: app + Kit, base_branch = itself"]
        b["garage-007-modulo: app + Kit, base_branch = itself"]
    end
    a --- la["labels feat-power:garage, feat-power:review-me, ..."]
    b --- lb["labels garage-007-modulo:garage, ..."]
```

**Commands.**

```bash
bin/dev verify                     # refresh, run the configured scenarios, check, write evidence, clean up
bin/dev verify happy-path --keep   # one scenario, and keep the installation to look at
bin/dev                            # create or refresh the installation for this branch
bin/dev scenario happy-path        # file one canned issue
bin/dev list                       # the installations
bin/dev clean <name>               # remove one: worktree, branches, issues, PRs, labels (asks; --yes skips)
```

`verify` pushes the install (Jobs branch from `origin/<base_branch>`), files
each scenario's issue, and runs `claude -p "/garage run <n>"` in the
installation. It then reads the Job's final stage and compares it with the
scenario's `expect:`. It exits non-zero on a mismatch and keeps the
installation. On a pass it writes `tmp/verify/<name>.md`, a table with the Job
ids, issue and PR links and each agent's verdict, and cleans up. Refreshing
refuses if Kit-owned files were edited in the installation, so an edit made in
the wrong place is never lost.

The headless session runs with `acceptEdits`, plain `Bash` allowed and `/tmp`
added (the builder's commands are compound and it writes the PR body to `/tmp`).
That is an unrestricted shell for the length of a Job: it runs in the throwaway
installation, but `gh` is not scoped to the dummy repo. Narrow `claude_args` in
`dev.local.json` if you want it tighter, and expect to see Jobs block when you do.

To run one by hand instead: `bin/dev`, then `bin/dev scenario <name>`, `cd` into
the installation, `claude`, `/garage run <n>`.

### Scenarios

A scenario is a canned issue in `dummy/scenarios/<name>.md`: the first line is
the title (`# `), the rest is the body. `bin/dev scenario <name>` files it with
`gh issue create` under the installation's queue label. It only files the
issue; you start the Job yourself with `/garage run <n>` and read what the
agents did in `garage/jobs/<id>/` (intake, spec, build, checks, review). The
scenario is the test for a prompt change: there is no unit test for it, so link
the issues, PRs and Job ids in your PR as evidence.

| Scenario | Exercises | Expected result | `bin/dev verify` |
|---|---|---|---|
| `happy-path` | intake, spec, build, gate, review, handover | a ready PR labeled `<name>:review-me` | `expect: handed-over` |
| `needs-info` | an ambiguous issue | Job waits in needs-info; `/garage feedback <n> <text>` reshapes the issue and it goes back to intake | `expect: needs-info`, stops at the first wait |
| `reject` | an out-of-scope issue | intake rejects it, with the reason on the issue | `expect: rejected` |
| `review-changes` | a PR review sends the Job back | run it to a handed-over PR, submit a PR review asking for a change, run `/garage run <n>` again | by hand: needs a person mid-way |

To add one, drop a file in `dummy/scenarios/` with an `expect:` line and add a
row to `dummy/scenarios/README.md`. A `gate-fail` scenario is not built yet.

## Not yet

Per-Job cost, parallel Jobs, auto-merge: tracked as issues.

Inspired by ZazenCodes' software factory for Claude Code; this Kit is written
from scratch.
