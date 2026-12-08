#!/usr/bin/env bash
# The dummy app's checks: the Gate. Exit 0 only when a branch is fit to review.
set -euo pipefail

for f in *.rb; do ruby -wc "$f" > /dev/null; done
for f in *_test.rb; do ruby "$f"; done
