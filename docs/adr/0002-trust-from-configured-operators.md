# The garage acts as a bot; trust comes from configured operators

## Status

Accepted.

## Context

The garage used to trust the `gh` login. That is the owner's own account, so the garage trusted the person running it. Once the garage acts as a separate bot account, the `gh` login is no longer the person the garage should listen to.

## Decision

- Trust comes from `operators` in `garage/config.json`. When it is not set, the garage falls back to the `gh` login, as before.
- The `bot` login in config is never trusted. Its plain comments and PR reviews are ignored as instructions and feedback, even when it is listed in `operators` or is the `gh` login. Its garage-marked comments are shown as context only.
- The bot's credentials stay per machine, outside the repo. Setting them up, and making the scripts act as the bot, come in follow-up issues.

## Consequences

- Each repo that uses the garage must set `operators` and `bot` to get the new behaviour.
- Changing who the garage trusts is hard to undo and easy to get wrong, so the rule is recorded here.
