# Epics run Slices one at a time, ordered by GitHub blocked-by

## Status

Accepted.

## Context

Some features are too big for one PR. The garage needs an order between the Slices of an Epic.

## Decision

- The order is GitHub's native blocked-by relationship. A Slice waits until every issue blocking it is merged.
- blocked-by is the only source of order. A `Depends on #n` line in an issue body is a readable mirror for people; if it disagrees with blocked-by, blocked-by wins, and the garage never parses the line.
- Slices run one at a time, as every Job does, each branching from `origin/<base_branch>`.
- Parallel Jobs and stacked PRs are left out for now.

## Consequences

- Parallel Jobs and stacked PRs each change the Job state machine and the "one running Job" rule, which a human decides, so they are not part of this.
- The order is data in GitHub, not in garage state, so parallel Jobs and stacked PRs can be added later without re-planning Epics.
- A Slice whose blocker needs a human stays in `wait` until the user acts; the garage never changes the plan by itself.
- The Queue needs GitHub's dependencies API; a plan without it makes the Queue fail instead of starting a blocked Slice.
