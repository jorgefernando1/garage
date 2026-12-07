# The garage acts as a bot; trust comes from configured operators

## Status

Accepted.

## Context

The garage used to trust the `gh` login. That is the owner's own account, so the garage trusted the person running it. Once the garage acts as a separate bot account, the `gh` login is no longer the person the garage should listen to.

## Decision

- Trust comes from `operators` in `garage/config.json`. When it is not set, the garage falls back to the `gh` login, as before.
- The `bot` login in config is never trusted. Its plain comments and PR reviews are ignored as instructions and feedback, even when it is listed in `operators` or is the `gh` login. Its garage-marked comments are shown as context only.
- The one exception: a comment from the `bot` login whose body starts with `<!-- garage-feedback -->` is the operator's words, posted through `/garage feedback`. It is trusted as operator feedback. Every other bot comment stays untrusted.
- The bot's credentials stay per machine, outside the repo. `garage/bin/as-bot` makes the scripts and the builder act as the bot, and `/garage bot-install` sets it up.
- The bot is optional. When `bot` is unset, `as-bot` runs commands as the `gh` login. When `bot` is set, a missing token is an error and never falls back to the human's account, so work is not silently attributed to the wrong person.

## Consequences

- Each repo that uses the garage must set `operators` and `bot` to get the new behaviour; without `bot` nothing changes about who the garage acts as.
- Changing who the garage trusts is hard to undo and easy to get wrong, so the rule is recorded here.
