# Contributing to IDSW Talk

## Prepare a change

Use the [local setup instructions](README.md#run-locally). Create a branch
from the latest `main`. Keep each pull request focused on one change.

For a bug fix, describe the steps to reproduce the problem. Add a test that
fails before the fix when you can. For a change to the interface, check the
affected pages on desktop and mobile. For a change to access rules, check
which roles can view the data and which roles can change it.

Use sample data in tests, screenshots, and reports. Keep environment files,
keys, sign-in links, and real speaker or reviewer data out of commits and
pull requests. Report a security issue privately to a maintainer.

## Check your work

Run `bin/ci` from the repository root. It checks Ruby style, dependencies,
JavaScript packages, and Rails security. It also runs the Rails tests, browser
tests, and a seed check in a temporary directory.

See the [local CI guide](docs/local-ci.md) for browser setup and troubleshooting.
If a check fails, include the command and a short error message in your report.
Remove private data before you share an excerpt.

## Open a pull request

Push your branch and open a draft pull request against `main`. Explain what
changed, why it changed, and how you checked it. Include screenshots for
visible changes and list any setup or migration steps.

Maintainers follow the [manual signoff process](docs/local-ci.md#attest-to-the-published-commit).
The full suite and an independent review must cover the same published commit.
After each new commit, repeat both checks. The maintainer verifies the results
before merging.
