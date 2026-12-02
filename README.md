# Local AI Factory

A Kit that turns rough ideas into shaped GitHub issues, and labeled issues into
pull requests, with Claude Code agents. You stay the one who merges.

```
/idea <rough idea>  ──grilling session──▶  issue labeled `idea` (rework with /idea #n)
                                            or `factory` (queued)
/factory run        ──▶ intake ──▶ spec ──▶ build ──▶ gate ──▶ review ──▶ PR handed over
                         │                    ▲        │ FAIL     │ CHANGES
                         │                    └────────┴──────────┘  (max 3 Rounds)
                         └─ NEEDS-INFO: questions on the issue · REJECT: reason on the issue
you                 ──▶ merge the PR, or submit a PR review and /factory run again
```

Words used here are defined in [GLOSSARY.md](GLOSSARY.md).

## Install into a Project

Needs Ruby 3.2+ (stdlib only), `git`, an authenticated `gh` with write access to
the Project's GitHub repo, and Claude Code.

```bash
bin/install ~/Projects/my-app          # copy the Kit, write starter files, create labels
cd ~/Projects/my-app && claude         # then, in Claude Code:
/factory setup                         # fill checks.sh and project.md, verify, commit
```

Push the install to the default branch before the first run: Jobs branch from
`origin/<base_branch>`.

## Use it

```
/idea <rough idea>           shape an idea into an issue
/idea #<n>                   rework an idea issue
/factory run                 build queued issues, one Job at a time
/factory run <n>             build issue #n now
/factory status              what runs, what waits on you
/factory feedback <n> <text> send a Job back for another Round
/factory reject <n> <reason> drop a Job that waits on a person
```

A finished Job is a **ready PR labeled `factory:review-me`**. Merge it to
accept it. To ask for changes, submit a PR review with comments (GitHub
doesn't let you "Request changes" on your own PR, and the factory opens PRs
as you, so a "Comment" review is the way), then run `/factory run`.

## Update a Project

```bash
bin/install --update ~/Projects/my-app
```

Overwrites the Kit-owned files (skills, agents, `factory/bin`, `factory/lib`),
adds new settings to `factory/config.json` with their defaults, and records the
Kit commit in `factory/.kit-version`. It never touches `factory/checks.sh`,
`factory/project.md` or your config values, and leaves the changes uncommitted
for you to review. Put Project-specific knowledge in `factory/project.md`, never
in a Kit-owned file: see [ADR 0001](docs/adr/0001-kit-and-project-owned-files.md).

## Configure

`factory/config.json` in the Project. Defaults:

| Setting | Default |
|---|---|
| `models` | intake, spec-writer, builder: `sonnet` |
| `reviewers.code` | always; `haiku` for low risk, `sonnet` for medium and high |
| `reviewers.security` | when intake flags `security`; `sonnet` |
| `max_rounds` | 3 |
| `protected_paths` | `factory/checks.sh`, `factory/config.json` |

`reviewers` is replaced as a whole, so removing one sticks. A new reviewer
needs a `.claude/agents/reviewer-<name>.md` and a `when` that is `always` or a
surface intake can flag.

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

Dashboard, per-Job cost, parallel Jobs, auto-merge: tracked as issues.

Inspired by ZazenCodes' software factory for Claude Code; this Kit is written
from scratch.
