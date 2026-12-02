# Split installed files into Kit-owned and Project-owned

Every Project gets the Kit's skills, agent prompts and scripts as **Kit-owned** files, identical in every Project and overwritten by `bin/install --update`. What differs per Project lives only in **Project-owned** files that the Kit writes once and never overwrites: `factory/checks.sh`, the values in `factory/config.json`, and `factory/project.md`. We chose this so updates stay a plain copy: agents learn a Project's specifics (what it is for, its security hot spots, what a human must always decide) by reading `factory/project.md`, instead of each Project editing its own copy of the agent prompts, which would turn every update into a merge.

## Consequences

- Never tailor a Kit-owned file inside a Project; the next update erases it. Put the knowledge in `factory/project.md`, or change the Kit.
- An update may add new settings to a Project's `config.json` with their defaults, but never changes a value that is already there.
