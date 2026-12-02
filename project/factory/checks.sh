#!/usr/bin/env bash
# The Project's checks: the Gate. Exit 0 only when a branch is fit to review.
#
# The Gate runs this file from the main checkout with a job's worktree as the
# working directory. Keep it non-interactive and deterministic, and never let
# it rewrite files (no --fix, no snapshot updates).
#
# /factory setup replaces the lines below with this Project's real commands, e.g.:
#
#   bundle install --quiet
#   bin/rubocop
#   bin/rails test
set -euo pipefail

echo "factory/checks.sh has no checks yet: run /factory setup." >&2
exit 1
