# Garage

A kit that turns rough ideas into shaped GitHub issues, and labeled issues into pull requests, using Claude Code agents.

## Language

### Setup

**Kit**:
This repository: the garage's skill, agents, scripts and install guide, copied into each Installation. It is distributed as a gem, installed with `garage-kit install`.
_Avoid_: Template, starter, framework

**Kit version**:
The version number the Kit's gem carries, recorded in an Installation's `garage/.kit-version` so `garage-kit update` can tell what it holds. Raised by a **Release**.
_Avoid_: Release (for the number; see **Release**), build

**Release**:
The act of cutting a new Kit version: raising the **Kit version**, committing it and tagging it `vX`, as `bin/release bump` does. It does not include pushing or publishing.
_Avoid_: Publish, ship

**Project**:
The repository whose issues the garage works on and whose code its Jobs change.
_Avoid_: Target repo, app, codebase

**Installation**:
A folder holding a copy of the Kit plus the garage's own files for one Project: its settings, checks, Jobs and logs. It is either in-project or alongside.
_Avoid_: Install, setup, instance

**In-project Installation**:
An Installation inside the Project, its garage files committed with the Project's code.
_Avoid_: Embedded install

**Alongside Installation**:
An Installation in a separate folder outside the Project, pointing at it with `project` in its `garage/config.json`; the Project holds none of the garage's files.
_Avoid_: External install, sidecar

**Garage files**:
The files that belong to the garage and live in the Installation: Kit-owned files, `garage/config.json`, `garage/project.md`, `garage/checks.sh` and `garage/jobs/`. Never part of a Job's pull request.
_Avoid_: Garage config

**UI files**:
The paths a Project lists under `## UI files` in `garage/project.md` as the files that make up what a user sees; intake and the UX and UI reviewers use them to decide whether a change touches the UI.
_Avoid_: Views list, frontend paths

**Project work**:
A Job's git branch, worktree, commits and pull request, all in the Project's repository, in both kinds of Installation.
_Avoid_: Code changes

**Bot**:
An optional separate GitHub account the garage acts as, named by `bot` in an Installation's `garage/config.json`; never trusted as a source of instructions or feedback. When unset, the garage acts as the `gh` login.
_Avoid_: Service account, machine user

**Operator**:
A human whose issue comments and PR reviews the garage trusts as instructions and feedback, listed in `operators` in an Installation's `garage/config.json`.
_Avoid_: Owner, user, admin

### Ideas

**Idea session**:
An interactive conversation, started with `/garage idea`, that grills a rough idea into shape and ends by filing one Issue, or an Epic with its Slices.
_Avoid_: Brainstorm, grill, idea factory

**Idea**:
An Issue produced by an Idea session that is not yet in the Queue, waiting for the user to rework or queue it.
_Avoid_: Draft, backlog item

**Rough idea**:
An Issue filed by quick capture, labeled `garage:rough-idea`, holding the user's words and a summary, not yet shaped; `/garage idea #<n>` shapes it.
_Avoid_: Draft idea, raw idea

### Pipeline

**Epic**:
A parent Issue labeled `garage:epic`, shaped in an Idea session, that holds the plan for work bigger than one PR and never runs as a Job.
_Avoid_: Project, initiative, parent task

**Slice**:
One buildable Issue of an Epic, attached to it as a sub-issue and ordered by blocked-by; it runs as a Job.
_Avoid_: Task, story, sub-task

**Queue**:
The set of open Issues in a Project labeled `garage`; the only work the pipeline picks up.
_Avoid_: Backlog, inbox

**Job**:
One Issue's journey through the pipeline, from intake to a pull request the user merges, or to a rejection.
_Avoid_: Task, run, ticket

**Intake**:
The decision whether a queued Issue gets built, at what scope, and with what risk.
_Avoid_: Triage, screening

**Gate**:
The Project's own checks run against a Job's branch; a deterministic pass or fail, never an agent's opinion.
_Avoid_: CI, tests, validation

**Round**:
One build → Gate → Review pass within a Job; a Job gets a limited number before it needs the user.
_Avoid_: Iteration, attempt, cycle

**Review**:
An agent's verdict on a Job's branch through one lens (code, security, adversarial, UX or UI): pass or changes.
_Avoid_: Audit, check

**Claim chain**:
The links from the issue's stated problem, through the spec and the PR description, to what the diff does; the adversarial reviewer checks that each link holds.
_Avoid_: Traceability, requirements trace

**Reshaped issue**:
The issue body the garage rewrites from intake's `issue-v<k>.md` after a rework, replacing the earlier body, which stays in the Job folder.
_Avoid_: Updated issue, new version

**Handover**:
The end of a successful Job: a ready pull request left for the user to merge.
_Avoid_: Approval, escalation, merge
