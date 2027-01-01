# Local CI and signoff

Run `bin/ci` from the repository root. This command does not post GitHub statuses,
commit files, or start the development server. Install Ruby 4.0.10, Bundler,
SQLite, libvips, and Chrome first. Run `BUNDLE_FROZEN=true bundle install` to
install the locked gems. The runner checks that the gems are present.

Chrome 158 rejects Capybara's browser reset. If this occurs, download
[Chrome for Testing 157](https://googlechromelabs.github.io/chrome-for-testing/known-good-versions-with-downloads.json).
Set `IDSW_TEST_CHROME_BINARY` to the absolute path of its executable when you
run `bin/ci`. Selenium Manager selects the matching driver. To select a local
ChromeDriver explicitly, set `SE_CHROMEDRIVER` to its executable path too.
See [Capybara issue 2865](https://github.com/teamcapybara/capybara/issues/2865).

The runner sets `RAILS_ENV=test`, enables eager loading with `CI=true`, and uses
two test workers by default. Set `PARALLEL_WORKERS` to change that limit.
It creates a new temporary directory and prints its path. The primary and audit
SQLite databases, test uploads, test log, temporary files, and browser failure
screenshots use that directory. The directory remains after the run. Browser
servers bind to loopback ports assigned by the operating system. Tests use
fixtures and simulated email. Provider tests replace the HTTP transport with
test responses. The runner removes inherited database URLs, Resend sending and receiving keys,
the webhook signing key, and VAPID values.
It does not run `bin/setup`, clear old screenshots, or prepare development data.
Rails can still build ignored test assets within this checkout.

## Required checks

| Hosted CI job | Local command |
| --- | --- |
| Ruby security | `bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error` and `bin/bundler-audit` |
| JavaScript security | `bin/importmap audit` |
| Ruby style | `bin/rubocop` |
| Rails tests | `bin/rails db:test:prepare test` |
| Browser tests | `bin/rails db:test:prepare test:system` |
| Additional local seed check | `bin/rails db:seed:replant` |

`bin/ci` supplies the test environment for all commands. The stricter Brakeman
options fail on warnings and errors. RuboCop uses its normal local formatter.
Failure screenshots are in `<printed directory>/screenshots`; keep them with the
run log outside the checkout. Keep failed run evidence as well as passing logs.

## Attest to the published commit

Use the single context `signoff/idsw-talk-ci` for the full check list above.
Use [gh-signoff v0.4.1](https://github.com/basecamp/gh-signoff/tree/v0.4.1).
Its tag resolves to commit `02e0cf9c11c9a1587784fec17c07b93fcb22ec24`.
Follow the [official commands](https://github.com/basecamp/gh-signoff/blob/v0.4.1/README.md).

```sh
# Install only if absent. Do not update a shared extension during another run.
gh extension install basecamp/gh-signoff --pin 02e0cf9c11c9a1587784fec17c07b93fcb22ec24
gh signoff version # Must report 0.4.1.

# Commit and push the final changes before this block. Run from the repo root.
# Use a shell with pipefail (bash or zsh). Save evidence outside the checkout.
set -euo pipefail
branch=$(git symbolic-ref --short HEAD)
sha=$(git rev-parse HEAD)
verify_head() {
  test -z "$(git status --porcelain --untracked-files=all)" &&
  test "$(git rev-parse HEAD)" = "$sha" &&
  test "$(git ls-remote --exit-code origin "refs/heads/$branch" | cut -f1)" = "$sha"
}
verify_head

# Remove any prior green claim before starting. This red status means incomplete.
gh signoff fail --commit "$sha" --description "Full local CI started; result incomplete" idsw-talk-ci
if bin/ci 2>&1 | tee /ABSOLUTE/EXTERNAL/EVIDENCE/ci.log; then
  if verify_head; then
    gh signoff --commit "$sha" idsw-talk-ci
  else
    gh signoff fail --commit "$sha" --description "Local or published head changed; rerun required" idsw-talk-ci
    exit 1
  fi
else
  gh signoff fail --commit "$sha" --description "Full local CI failed; see retained run evidence" idsw-talk-ci
  exit 1
fi
gh api "repos/idsw-dev/talk/commits/$sha/status"
```

Replace the absolute log path before running. Keep the printed temporary directory
and full log outside the checkout, including failed runs. An interrupted run must
keep its red status. Do not use `--force`. Do not use `bin/setup` for CI: it prepares
development data, clears files, and can start a server. The runner does not commit
or post statuses. RuboCop cache uses the new temporary directory too.

Success requires every check to pass, a clean tree before and after the run, and
local HEAD equal to the published branch head throughout verification. A named
SHA selects the status target; it does not prove that local files match it.
Every new commit, including documentation changes, invalidates evidence for the
previous head. Push the new commit and repeat the full run and independent review.
From another checkout, check out the exact commit, verify its clean tree and the
published branch head, then run the full suite before posting success.

## Voluntary manual merge discipline

Maintainers use voluntary signoff. GitHub can still accept a merge or a direct push.
Before merging, the operator must read the PR's current full head SHA, check that
`signoff/idsw-talk-ci` is successful for that exact SHA, read its full run evidence,
and check independent review of that same SHA. Keep the PR draft until the review
process is complete. Only the operator merges unless separately authorized.
