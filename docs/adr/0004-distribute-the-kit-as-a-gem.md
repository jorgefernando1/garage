# Distribute the Kit as a gem

## Status

Accepted.

## Context

The Kit was installed by running the `install` script in `bin/` from a checkout of this repository, and its `--update` flag brought an Installation up to date. The Installation recorded the Kit's git commit, which says nothing about whether one Kit is newer than another and means nothing outside a checkout. Running the Kit from a checkout also ties it to a path on one machine.

## Decision

- The Kit is packaged as the `garage-kit` gem with a `garage-kit` command: `garage-kit install [--project PATH] [DIR]` and `garage-kit update [--force] [DIR]`. They replace the `bin/` install script and its `--update` flag, which are removed.
- An Installation records the gem's version (`Kit::VERSION`) in `garage/.kit-version`, with the list of Kit-owned files, instead of a commit.
- `garage-kit update` refuses a downgrade (the Installation holds a newer Kit version than the gem being run) unless `--force` is given.
- The gem has no runtime dependencies and the command uses only the standard library.
- ADR 0001 is unchanged: which files are Kit-owned and which are Project-owned stays the same.

## Consequences

- This is hard to undo: Installations carry a gem version, and the command name is part of every user's habits and docs.
- The name is `garage-kit`, not `garage`, which is not ours to take. There is no push to rubygems yet; the gem is built and installed from a checkout, or used from a Gemfile `path:`.
- `bin/release bump patch|minor|major` raises the version in `lib/kit/version.rb`, commits it and adds a local annotated tag `vX`. It never pushes and writes no changelog; publishing is still by hand.
- `bin/dev`, `bin/test` and `bin/release` stay for working on the Kit itself.
