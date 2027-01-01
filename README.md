# IDSW Talk

IDSW Talk helps the Indonesia Software Conference team collect, review, and
schedule talks and workshops. It runs on Ruby on Rails and uses SQLite.

- Speakers sign in by email, save drafts, submit proposals, and respond to invitations.
- Reviewers score proposals against a rubric and record conflicts of interest.
- Organizers manage the call for proposals, send decisions, and build the schedule.
  Organizers and program leads use passkeys for privileged actions.

## Run locally

Install Ruby 4.0.10, Bundler 4.0.12, SQLite, and libvips. Use a new checkout
and a local development environment. The app simulates email in development.
You can try it without a mail service or production credentials.

```sh
git clone https://github.com/idsw-dev/talk.git
cd talk
BUNDLE_FROZEN=true bundle install
bin/setup --skip-server
bin/rails db:seed
bin/dev
```

Open [the local site](http://localhost:3000). Use `localhost` throughout the
session so the browser can verify your passkey.

## Try the organizer workflow

1. Request a sign-in link for `organizer@example.com` on the [sign-in page](http://localhost:3000/session/new).
2. In another terminal, run `bin/rails console` and enter
   `EmailDelivery.recent.first.body_snapshot`. Open the link from the message.
3. Follow the [passkey setup guide](docs/local-operator-guide.md#bootstrap-an-existing-organizer-passkey).
4. Open [conference setup](http://localhost:3000/organizer/setup). The sample
   conference uses 2026 dates. Set a current submission period and an edit
   deadline before you try to submit a proposal.

## Development

Install Chrome for the browser tests. Run `bin/ci` from the repository root.
See the [contribution guide](CONTRIBUTING.md) for the review process.

- [Local operator guide](docs/local-operator-guide.md)
- [Reviewer and organizer API](docs/api-v1.md)
- [Organizer inbox and notifications](docs/organizer-inbox.md)
- [Passkey and role rules](docs/privileged-authentication.md)
