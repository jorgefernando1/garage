# An Installation can live alongside the Project

## Status

Accepted.

## Context

The Kit used to be installed only inside the Project, so the garage's root and the Project's git root were the same folder. That made it hard to improve the Kit with itself: the garage working on this repo would have to be installed in it and would rewrite the files it is running from. It also ruled out Projects where the garage's files cannot be committed.

## Decision

- An Installation is either in-project (the default) or alongside: a separate folder, installed with `bin/install --project <project-path> [--installation <path>]` (the current directory by default), pointing at the Project with `project` in `garage/config.json`. `project` defaults to `..`, so the in-project install is the same code path with both roots equal.
- The layout is identical in both kinds: `garage/` and `.claude/` at the Installation root. You run `claude` in the Installation.
- Project work (branches, worktrees in `<project>/.worktrees/`, commits, PRs) stays in the Project's repository. Only the Garage files live in the Installation.
- The installer makes an alongside Installation a git repo (if it is not one) so every `--update` is reviewable and revertible. In the Project it only appends `/.worktrees/` to `.gitignore`, uncommitted, and never commits or pushes.
- One Installation per Project, documented and not enforced.

## Consequences

- Improving the Kit looks like this: edit the Kit repo, then `bin/install --update` the alongside Installation when done. The factory that builds the Kit runs a copy of it, not the files being edited.
- A bad Kit update can break the Installation that builds the Kit, which is why the Installation is its own git repo.
- The Garage files are no longer versioned with the Project's code, and `protected_paths` never matches in an alongside install, because the Gate lives outside the Project's repo.
- The Installation's own state (settings, `project.md`, `checks.sh`) is not shared with other people unless they share the Installation repo.
