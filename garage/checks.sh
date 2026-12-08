#!/usr/bin/env bash
# The Gate for the garage's own repo: the Kit's tests. They include a check that
# the installed copy of the Kit at the repo root matches kit/ (see test/self_install_test.rb).
# Prompt changes are verified separately with bin/dev verify, which needs GitHub and Claude.
set -euo pipefail

bin/test
