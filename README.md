# Garage

A Kit that turns rough ideas into shaped GitHub issues, and labeled issues into
pull requests, with Claude Code agents. You stay the one who merges.

```
/idea <rough idea>  ──grilling session──▶  issue labeled `idea` (rework with /idea #n)
                                            or `garage` (queued)
/garage run        ──▶ intake ──▶ spec ──▶ build ──▶ gate ──▶ review ──▶ PR handed over
                         │                    ▲        │ FAIL     │ CHANGES
                         │                    └────────┴──────────┘  (max 3 Rounds)
                         └─ NEEDS-INFO: questions on the issue · REJECT: reason on the issue
you                 ──▶ merge the PR, or submit a PR review and /garage run again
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
/idea <rough idea>           shape an idea into an issue
/idea #<n>                   rework an idea issue
/garage run                 build queued issues, one Job at a time
/garage run <n>             build issue #n now
/garage status              what runs, what waits on you
/garage feedback <n> <text> send a Job back for another Round
/garage reject <n> <reason> drop a Job that waits on a person
```

A finished Job is a **ready PR labeled `garage:review-me`**. Merge it to
accept it. To ask for changes, submit a PR review with comments (GitHub
doesn't let you "Request changes" on your own PR, and the garage opens PRs
as you, so a "Comment" review is the way), then run `/garage run`.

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
| `bot` | unset; the login the garage acts as, never trusted |
| `operators` | unset, meaning the `gh` login; logins whose comments and PR reviews count |

`reviewers` is replaced as a whole, so removing one sticks. A new reviewer
needs a `.claude/agents/reviewer-<name>.md` and a `when` that is `always` or a
surface intake can flag.

Trust comes from `operators`, and the `bot` is never trusted even when listed
there: see [ADR 0002](docs/adr/0002-trust-from-configured-operators.md).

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
lib/        the installer
bin/        install, test
test/       Minitest; bin/test runs it
```

## Develop

```bash
bin/test
```

The tests drive the real scripts against temporary git repos with a fake GitHub.

## Not yet

Per-Job cost, parallel Jobs, auto-merge: tracked as issues.

Inspired by ZazenCodes' software factory for Claude Code; this Kit is written
from scratch.
