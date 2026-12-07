# Project notes for the garage

## What this project is for

A tiny Calculator library, used only to exercise the garage. Anything that
fits in one small Ruby class with tests belongs; anything needing a service,
a database or a UI does not.

## Who uses it

Nobody. The garage's developers read the Jobs, not the code.

## Security hot spots

None. There is no input from outside the process.

## A human always decides

New files outside the repo root, new dependencies, and changes to `garage/`.

## Notes for the builder

Plain Ruby, Minitest only, no Gemfile. Run `bash garage/checks.sh` before handing over.
