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
lib/        the installer
docs/adr/   decisions worth keeping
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
