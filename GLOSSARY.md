# Garage

A kit that turns rough ideas into shaped GitHub issues, and labeled issues into pull requests, using Claude Code agents.

## Language

### Setup

**Kit**:
This repository: the garage's skill, agents, scripts and install guide, installed into each Project.
_Avoid_: Template, starter, framework

**Project**:
A repository the Kit is installed into, whose issues the garage works on.
_Avoid_: Target repo, app, codebase

**Bot**:
An optional separate GitHub account the garage acts as, named by `bot` in a Project's `garage/config.json`; never trusted as a source of instructions or feedback. When unset, the garage acts as the `gh` login.
_Avoid_: Service account, machine user

**Operator**:
A human whose issue comments and PR reviews the garage trusts as instructions and feedback, listed in `operators` in a Project's `garage/config.json`.
_Avoid_: Owner, user, admin

### Ideas

**Idea session**:
An interactive conversation, started with `/garage idea`, that grills a rough idea into shape and ends by filing one Issue.
_Avoid_: Brainstorm, grill, idea factory

**Idea**:
An Issue produced by an Idea session that is not yet in the Queue, waiting for the user to rework or queue it.
_Avoid_: Draft, backlog item

**Rough idea**:
An Issue filed by quick capture, labeled `garage:rough-idea`, holding the user's words and a summary, not yet shaped; `/garage idea #<n>` shapes it.
_Avoid_: Draft idea, raw idea

### Pipeline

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
An agent's verdict on a Job's branch through one lens (code or security): pass or changes.
_Avoid_: Audit, check

**Reshaped issue**:
The issue body the garage rewrites from intake's `issue-v<k>.md` after a rework, replacing the earlier body, which stays in the Job folder.
_Avoid_: Updated issue, new version

**Handover**:
The end of a successful Job: a ready pull request left for the user to merge.
_Avoid_: Approval, escalation, merge
