# Scenarios

One issue per file: an optional `expect: <stage>` front matter (the stage the
Job should end in: `handed-over`, `needs-info`, `rejected`), then the title
(`# `) on its own line, then the body. `bin/dev scenario <name>` files it under
the installation's queue label. `bin/dev verify` runs every scenario that has an
`expect` and checks the Job ended there; one without it (`review-changes`)
needs a person in the middle and is run by hand.

| Scenario | Exercises |
|---|---|
| `happy-path` | intake, spec, build, gate, review, handover |
| `needs-info` | intake asks questions; `/garage feedback` reshapes the issue |
| `reject` | intake rejects an out-of-scope issue |
| `review-changes` | a PR review sends the Job back to the builder |
