# Local AI Factory

A kit that turns rough ideas into shaped GitHub issues, and labeled issues into pull requests, using Claude Code agents.

## Language

### Setup

**Kit**:
This repository: the factory's skill, agents, scripts and install guide, installed into each Project.
_Avoid_: Template, starter, framework

**Project**:
A repository the Kit is installed into, whose issues the factory works on.
_Avoid_: Target repo, app, codebase

### Ideas

**Idea session**:
An interactive conversation with the user that grills a rough idea into shape and ends by filing one Issue.
_Avoid_: Brainstorm, grill, idea factory

**Idea**:
An Issue produced by an Idea session that is not yet in the Queue, waiting for the user to rework or queue it.
_Avoid_: Draft, backlog item

### Pipeline

**Queue**:
The set of open Issues in a Project labeled `factory`; the only work the pipeline picks up.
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

**Handover**:
The end of a successful Job: a ready pull request left for the user to merge.
_Avoid_: Approval, escalation, merge
