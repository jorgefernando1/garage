# Scenarios

One issue per file: the first line is the title (`# `), the rest is the body.
`bin/dev scenario <name>` files it under the installation's queue label.

| Scenario | Exercises |
|---|---|
| `happy-path` | intake, spec, build, gate, review, handover |
| `needs-info` | intake asks questions; `/garage feedback` reshapes the issue |
| `reject` | intake rejects an out-of-scope issue |
| `review-changes` | a PR review sends the Job back to the builder |
