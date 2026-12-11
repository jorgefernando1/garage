# Garage

A Kit that turns rough ideas into shaped GitHub issues, and labeled issues into
pull requests, with Claude Code agents. You stay the one who merges.

```mermaid
flowchart LR
    idea["/garage idea &lt;rough idea&gt;"] -->|"shape now: grilling session"| queued["issue labeled garage (queued)"]
    idea -->|"shape now, too big for one PR: Epic"| epic["Epic with Slices labeled garage"]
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

## Install

Needs Ruby 3.2+ (stdlib only), `git`, an authenticated `gh` with write access to
the Project's GitHub repo, and Claude Code. An **Installation** is either
in-project or alongside; both have the same layout (`garage/` and `.claude/` at
its root) and you run `claude` in the Installation. See
[ADR 0003](docs/adr/0003-alongside-installation.md).

The Kit is the `garage-kit` gem. Build and install it from this checkout:

```bash
gem build garage-kit.gemspec && gem install ./garage-kit-*.gem
```

Or use it from a git checkout through a Gemfile (`bundle exec garage-kit ...`):

```ruby
gem "garage-kit", path: "../garage"
```

Commands: `garage-kit install [--project PATH] [DIR]`, `garage-kit update
[--force] [DIR]`, `garage-kit version`, `garage-kit help`. `DIR` defaults to the
current folder. The Kit version is recorded in `garage/.kit-version`. See
[ADR 0004](docs/adr/0004-distribute-the-kit-as-a-gem.md).

**In-project**: the Installation is the Project's own root, and its garage
files are committed with the Project's code.

```bash
garage-kit install ~/Projects/my-app   # copy the Kit, write starter files, create labels
cd ~/Projects/my-app && claude         # then, in Claude Code:
/garage setup                         # fill checks.sh and project.md, verify, commit
```

Push the install to the default branch before the first run: Jobs branch from
`origin/<base_branch>`.

**Alongside**: the Installation is a separate folder; the Project holds none of
the garage's files. Say where the Project is with `--project` and where the
Installation goes with `[DIR]` (created if missing; without it, the current
directory):

```bash
garage-kit install --project ~/Projects/my-app ~/Projects/my-app-garage
cd ~/Projects/my-app-garage && claude    # then: /garage setup
```

It refuses a folder that already has a `garage/` (or any clashing file) and the
Kit repo itself. It sets `project` in `garage/config.json`, takes `base_branch`
from the Project's default branch, creates the labels on the Project's repo,
runs `git init` with a first commit if the folder is not yet a git repo, and
ignores `/garage/jobs/` there. In the Project it only appends `/.worktrees/` to
`.gitignore` if the line is missing, **uncommitted**: commit it yourself. It
never commits or pushes in the Project. Branches, worktrees
(`<project>/.worktrees/<id>`), commits and PRs stay in the Project's repo;
only the Garage files live in the Installation. Keep one Installation per
Project (not enforced).

**Improve the Kit with itself**: install an alongside Installation for this
repo, edit the Kit here, and run `garage-kit update` in the Installation when
done. The garage that builds the Kit runs a copy of it, never the files being
edited, and the Installation's own git repo makes a bad update easy to revert.

## Use it

```
/garage idea <rough idea>   shape an idea into an issue or an Epic, now or later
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

## Update

```bash
garage-kit update ~/Projects/my-app   # an Installation, by path [DIR]
cd ~/Projects/my-app-garage && garage-kit update   # the current directory
```

Overwrites the Kit-owned files (skills, agents, `garage/bin`, `garage/lib`),
adds new settings to `garage/config.json` with their defaults, and records the
Kit version in `garage/.kit-version`. `update` refuses a downgrade (an Installation recorded
with a newer Kit version than the one you run) unless you pass `--force`. It never touches `garage/checks.sh`,
`garage/project.md` or your config values, and leaves the changes uncommitted
for you to review (the status shown is the Installation's). An alongside
Installation also gets its labels from `project` in its config, and the
Project's `.gitignore` gets the `/.worktrees/` line if it is missing, again
uncommitted. Put Project-specific knowledge in `garage/project.md`, never
in a Kit-owned file: see [ADR 0001](docs/adr/0001-kit-and-project-owned-files.md).

## Configure

`garage/config.json` in the Installation. Defaults:

| Setting | Default |
|---|---|
| `project` | `..`: the Project checkout, absolute or relative to the `garage/` folder. An alongside install writes `../../<name>` for a sibling Project, else an absolute path |
| `models` | intake, spec-writer, builder: `sonnet` |
| `reviewers.code` | enabled; always; `haiku` for low risk, `sonnet` for medium and high |
| `reviewers.security` | enabled; when intake flags `security`; `sonnet` |
| `reviewers.adversarial` | disabled; always; `sonnet` |
| `reviewers.ux` | disabled; when intake flags `ui`; `sonnet` |
| `reviewers.ui` | disabled; when intake flags `ui`; `haiku` for low risk, `sonnet` for medium and high |
| `max_rounds` | 3 |
| `protected_paths` | `garage/checks.sh`, `garage/config.json` (never matches in an alongside Installation: the Gate lives outside the Project's repo) |
| `bot` | unset, meaning the garage acts as the `gh` login; otherwise the separate account it acts as, never trusted |
| `operators` | unset, meaning the `gh` login; logins whose comments and PR reviews count |

`reviewers` is replaced as a whole. Each entry takes `"enabled": true|false`
(missing means true). Switching a reviewer off is `enabled: false`;
`garage-kit update` adds new Kit reviewers as disabled and never changes
entries you have. Changing `enabled` affects only Jobs routed afterwards. With
none enabled, Jobs go from a passing gate to handover. A new reviewer
needs a `.claude/agents/reviewer-<name>.md` and a `when` that is `always` or a
surface intake can flag (`security` or `ui`). `ui` is judged from the
`## UI files` section of `garage/project.md`, which `/garage setup` fills.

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
stage, refreshed every 5 seconds. Serve `garage/` from the Installation root with
Python 3, then open http://localhost:8000/dashboard.html:

```bash
cd garage && python3 -m http.server 8000 --bind 127.0.0.1
```

## Layout

```
kit/        Kit-owned files, copied into each Installation at the same paths
project/    Project-owned starter files, written once at install
lib/        the installer and the dummy-Project tooling (dev.rb)
dummy/      fixture for bin/dev: a tiny app, its checks, and the scenarios
docs/adr/   decisions worth keeping
bin/        test, dev, release
test/       Minitest; bin/test runs it
```

An Installation has the same shape in both kinds:

```
<installation>/garage/        config.json, project.md, checks.sh, bin/, lib/, jobs/ (ignored)
<installation>/.claude/       the skill and agents
<project>/.worktrees/<id>/    one worktree per Job, in the Project's repo (ignored there)
```

For an in-project Installation `<installation>` and `<project>` are the same folder.

## Develop

```bash
bin/test
```

To cut a release, run `bin/release bump patch|minor|major` on a clean `main`. It
rewrites `lib/kit/version.rb`, commits "Bump version to X" and adds the
annotated tag `vX`. It does not push.

The tests drive the real scripts against temporary git repos with a fake GitHub.

### Try the skills and agents in a dummy Project

`bin/test` covers the Ruby scripts. The skills and agents
(`kit/.claude/skills/garage/SKILL.md`, `kit/.claude/agents/*.md`) only run in a
real Claude Code session inside an Installation, so `bin/dev` builds a
throwaway one for you. All edits happen in this repo: the installation is a
build output, never edited and never copied back.

```mermaid
flowchart TD
    kit["this repo: kit/ + dummy/ fixture"] -->|"bin/dev"| inst["installation: dummy repo, branch NAME,<br/>worktree under installations/NAME"]
    inst -->|"bin/dev scenario happy-path"| issue["issue labeled NAME:garage"]
    issue -->|"cd installation; claude; /garage run n"| job["Job: intake, spec, build, gate, review, PR"]
    job -->|"behaves wrong"| edit["edit the Kit here"]
    edit -->|"bin/dev (refresh)"| inst
    job -->|"behaves right"| ship["bin/test green, open the PR with the Job ids as evidence"]
    ship -->|"bin/dev clean NAME"| gone([installation, issues, PRs and branches removed])
```

**How it is laid out.** One dummy repo (default `../garage-dummy`, or
`$GARAGE_DUMMY`) holds one orphan branch per installation, each checked out as a
worktree under `<dummy>/installations/<name>`. Each installation is a complete
Project with the garage at its root, seeded from `dummy/` (a small Calculator
app, `garage/checks.sh`, `garage/project.md`). Its `base_branch` is its own
name, so Jobs branch from it and PRs target it, and it gets its own labels
(`<name>:garage`, `<name>:review-me`, ...), so `/garage run` in one installation
never sees another's issues. Its git identity is set locally and the fixture
sets no `bot`, so nothing of yours or a bot's is baked in.

```mermaid
flowchart LR
    subgraph dummy["dummy repo (one, shared)"]
        main["main: README only"]
        a["001_power: app + Kit, base_branch = itself"]
        b["002_modulo: app + Kit, base_branch = itself"]
    end
    a --- la["labels 001_power:garage, 001_power:review-me, ..."]
    b --- lb["labels 002_modulo:garage, 002_modulo:review-me, ..."]
```

**Commands.**

```bash
bin/dev init                       # once: create the dummy repo (local bare origin, nothing on GitHub)
bin/dev init --remote git@github.com:you/garage-dummy.git   # or use a real, empty GitHub repo
bin/dev                            # create or refresh the installation named after this branch
bin/dev 001_power                  # same, with an explicit name
bin/dev scenario happy-path        # file a canned issue in the installation
bin/dev list                       # the installations
bin/dev clean 001_power            # remove it (asks first; --yes skips)
```

`bin/dev` installs the Kit, applies the fixture's `checks.sh` and `project.md`,
commits and pushes the install (Jobs branch from `origin/<base_branch>`, so it
must be pushed). Re-running it refreshes the Kit with `--update` in seconds, and
refuses if Kit-owned files were edited in the installation, so an edit made in
the wrong place is never lost. A Job already running keeps its old agents (the
Kit is copied at install time): run a new Job, or `/garage feedback <n>` after
the fix. With the default local origin nothing is written to GitHub, and
`scenario` and `clean` only print what they would do; point `init --remote` at a
real repo to run Jobs for real.

A typical loop, after changing a prompt in `kit/.claude/agents/builder.md`:

```bash
bin/dev                            # refresh the installation with the change
bin/dev scenario happy-path        # prints: Filed https://github.com/you/garage-dummy/issues/7
cd ../garage-dummy/installations/<name>   # the path bin/dev printed
claude                             # then: /garage run 7
```

Always use `/garage run <n>` here: the dummy repo's issues are shared, and the
number is the sure way to pick yours.

### Scenarios

A scenario is a canned issue in `dummy/scenarios/<name>.md`: the first line is
the title (`# `), the rest is the body. `bin/dev scenario <name>` files it with
`gh issue create` under the installation's queue label. It only files the
issue; you start the Job yourself with `/garage run <n>` and read what the
agents did in `garage/jobs/<id>/` (intake, spec, build, checks, review). The
scenario is the test for a prompt change: there is no unit test for it, so link
the issues, PRs and Job ids in your PR as evidence.

| Scenario | Exercises | Expected result |
|---|---|---|
| `happy-path` | intake, spec, build, gate, review, handover | a ready PR labeled `<name>:review-me` |
| `needs-info` | an ambiguous issue | Job waits in needs-info; `/garage feedback <n> <text>` reshapes the issue and it goes back to intake |
| `reject` | an out-of-scope issue | intake rejects it, with the reason on the issue |
| `review-changes` | a PR review sends the Job back | run it to a handed-over PR, submit a PR review asking for a change, run `/garage run <n>` again |

To add one, drop a file in `dummy/scenarios/` and add a row to
`dummy/scenarios/README.md`. A `gate-fail` scenario is not built yet.

## Not yet

Per-Job cost, parallel Jobs, auto-merge: tracked as issues.

Inspired by ZazenCodes' software factory for Claude Code; this Kit is written
from scratch.
