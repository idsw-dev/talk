# Talk decisions and invitations

Organizers first set a proposal decision. Sending email is a separate action.
This prevents an email action from changing a decision and lets organizers
finish decisions before they contact speakers.

An acceptance email creates one invitation token. The token is not usable and
the two-day period does not start until the delivery is marked sent. A failed
delivery has no deadline. Retrying a failed delivery uses the same delivery
content and token. The mail provider idempotency key prevents a retry from
sending the same delivery twice.

The Send action does not create a second delivery while a delivery is pending
or sent. After a failed delivery, use Retry from Email deliveries. Retry uses
the current failed invitation token and the original subject, body, delivery
mode, and provider details. A retry for an old delivery, an
invalidated invitation, or an expired invitation is refused. After expiry,
the organizer must accept the talk again before sending a new acceptance
email. That creates a new token and a new two-day period.

The expiry job and confirmation both lock the invitation and proposal rows.
The first operation wins. If expiry happens first, the proposal is rejected
and confirmation is refused. If confirmation happens first, expiry does
nothing. Delivery finalization is idempotent. If the provider accepts mail but
the process stops before invitation activation, the recurring reconciler
finalizes the sent delivery without sending another email. It uses the stored
send time, so the deadline remains two days after delivery. Test delivery goes only to
the current organizer and has no token, deadline, proposal mutation, or
speaker recipient.

The invitation page shows two explicit POST actions: Confirm participation and
Reject invitation. GET requests do not expire or change an invitation. The
scheduled expiry job still rejects an unanswered proposal after two days;
a POST at or after the deadline also applies that automatic rejection.
A speaker rejection leaves the organizer decision unchanged. Speaker responses
use the labels `invitation accepted` and `invitation rejected` in the invitation
page, organizer decisions and detail, and speaker dashboard and preview.

A final response is stored once under the same proposal/invitation locks as
expiry. A duplicate or conflicting POST cannot change it or create another
notification. Existing confirmed invitations remain accepted without sending
historical notifications. When `submission_notification_email` is set, the
response transaction also stores one organizer email snapshot. If snapshot
creation fails, the response rolls back and the speaker can try again. When
no recipient is configured, the response is saved without mail. Notification
content contains the talk and response, without speaker identity or token.

After commit, the notification is queued through EmailDeliveryJob and the
existing mail provider. The recurring delivery reconciler requeues pending
response notifications if dispatch fails. Failed mail remains visible in the
organizer outbox. Automatic and manual retries keep the same snapshot, recipient,
delivery mode, and provider idempotency key. Duplicate jobs and retries share a durable delivery claim and skip a sent record. The database enforces one response
per invitation and one notification per response.

Response notifications also retain the sender value. Before the first real
provider attempt, the job commits an attempt timestamp with the delivery claim. A failed or interrupted
send can be retried for 23 hours from that timestamp. After this period, the job
and outbox Retry action refuse another send and show a message to verify the
provider result. This leaves one hour before the provider's documented
[24-hour key expiry](https://resend.com/changelog/idempotency-keys). A pending
notification that has never been attempted can still make its first send after
an extended queue delay. Sent notifications always remain complete.

Submitters also see the latest invitation on their own proposal list and detail
page. Pending delivered invitations show Accept invitation, Reject invitation,
and the deadline. These forms reuse the existing token-bound POST response
route. The token comes from the stored invitation email and is checked against
that invitation's digest. Owner-scoped proposal queries prevent another
submitter from obtaining the talk, response status, or token through these views.
A valid invitation-link holder can still respond without signing in.

Unsent mail has no response actions or deadline. Expired and cancelled invitations
have no response actions. The invitation link shows a clear unavailable state
without a GET mutation. Final responses show the exact accepted/rejected label
and a completed-state message. Signed-in owners can return to their own proposal
list from the completed invitation page.

All email jobs now use a claim on the root delivery, shared by retry attempts.
A short transaction checks eligibility, saves a random owner token and a
2-minute expiry, and preserves the first provider-attempt time and sender.
The provider request runs outside that transaction. The whole request is limited
to 30 seconds, and is shortened if needed to leave 30 seconds before claim expiry.
A delayed worker with insufficient claim time does not start a request. Bounded
connection/read/write timeouts and disabled hidden HTTP retries also apply. Another speaker can save a response while a provider request is pending.

A second short transaction saves the provider receipt and sent state only if the
same worker still owns the unexpired claim. A stale worker cannot save success
or failure, or release another worker's claim. Duplicate jobs leave a live claim
alone. After a worker stops, the recurring reconciler requeues pending deliveries;
an expired claim can be reclaimed under the same provider key and snapshot, within
the 23-hour retry window. This applies to decision mail and other shared email
service calls as well as organizer response notifications. Manual retries retain
the root snapshot and cannot run beside a live claim or successful receipt.

Provider receipts commit before invitation activation and other finalization.
If finalization fails, retry finalizes the sent delivery without another provider
call. If a worker stops after the provider accepts mail but before the receipt
commits, recovery repeats the identical request under the original provider key.
No network call belongs inside a caller's database transaction; queued jobs are
the normal delivery entry point.


Organizer navigation includes Talk Decisions for organizers and owners, in both
the desktop menu and the mobile navigation. The list filters submitted talks by
conference session format and organizer decision (pending, accepted, rejected).
Blank values mean All. Filters combine, reject invalid or foreign format values,
and stay in the URL through decision, mail, template, and detail/back actions.
The type choices use the current conference’s active session formats, as in
submission. Inactive formats cannot be used as filters. Historical talks still
appear under All talk types, with their stored type or “Not specified”. Accepted
organizer decisions appear first; each group keeps title order with ID as a tie
breaker. Invitation responses do not control this order.

Select all filtered checks every talk in the current filtered result. The list has
no pagination. A selected count shows partial selection, and Clear selection
unchecks all talks. Individual checkboxes remain available.

Filtering clears checked talks immediately and clears browser-cached selection.
Bulk actions intersect explicit selected IDs with the filtered submitted talks in
the current conference; a hidden, draft, or foreign talk cannot join the action.

An accepted or rejected organizer decision locks speaker edit, submit, delete,
and retraction controls independently of the invitation response. The list links
the talk title to readable detail instead of a Preview button. Invitation choices
and status remain available. Pending organizer decisions keep the existing
speaker workflow. Edit and retraction requests recheck state under the proposal
lock, and model retraction also reloads state under that lock.

Before a rejection is queued or dispatched, the application checks for another
submitted proposal with an organizer decision of `accepted`, owned by the same
user account in the same conference. Invitation confirmation is not required.
Speaker names, co-speakers, and acceptances in other conferences do not match.
The rejected decision stays unchanged. Protected sends create a `skipped` outbox
snapshot without a mail job. Individual and bulk results count this reason
separately from duplicates and wrong decisions. The decision list, detail, and
outbox link to the accepted talks, including talks outside the current filters.
Talk type remains below the title on desktop and mobile; there is no extra type
column. Active-type filters and accepted-first ordering stay in use.

Pending rejection jobs check again before any provider request. Automatic
retries, queued manual retries, and work requeued by the reconciler use the same
check. A manual retry that is now protected becomes skipped without another
attempt row. Skipped records are terminal; the reconciler does not requeue them.
Pending records show the current protection reason. Skipped records keep the
accepted talk IDs; removed or foreign-conference IDs show unavailable text
without a link. An unsent rejection with a removed proposal, a changed decision,
or a mismatched conference is also skipped. Organizer test mail has an explicit
stored test marker and a recipient of the current organizer. It has no proposal
and intentionally bypasses this recipient protection.

The application uses one host and a shared persistent SQLite storage volume.
A kernel file lock beside the primary database serializes organizer decisions
and rejection dispatch for each conference and canonical owner. The lock starts
before the fresh eligibility check and remains held through the bounded provider
request and receipt commit. No primary database transaction spans the network.
A conflicting decision or job fails promptly and can be retried; bulk decision
results report which talks could not be saved. Other owners and conferences
can continue. A database claim expiry does not release this kernel lock, so a
paused worker cannot send after a competing acceptance commits. Process death
releases the lock automatically; later jobs check eligibility again. Lock files
must not be removed while workers run. A future move to multiple hosts or storage
without shared kernel locks requires a replacement dispatch gate before rollout.

Stored provider receipts and sent history take priority over suppression and
remain complete. Existing root claims and provider idempotency keys still protect
recovery from duplicate mail. As before, a provider acceptance followed by worker
death before receipt persistence is an unknown result; if another talk is accepted
before recovery, the unsent local snapshot is skipped and no further request is
made. Its original first-attempt timestamp remains available for provider review.


Send Email resolves the message type from the latest invitation response first.
Either invitation accepted or invitation rejected uses the generic template.
Without a response, an accepted organizer decision uses acceptance and a rejected
decision uses rejection. Pending decisions without a response cannot send mail.
Generic mail does not create or change an invitation or apply rejection suppression.
Message settings includes all three templates and organizer-only tests.
The saved decision button is hidden; the opposite decision remains available.

Send email selected accepts mixed states. Its read-only preview lists each talk,
recipient, resolved type, template, subject, and rendered message, or an exclusion
reason. The secure acceptance link is a clearly labelled placeholder until send.
The signed confirmation includes message content and the invitation response,
as well as the existing decision, recipient, selection, filter, and delivery state.
Changes require a fresh review. Confirmation remains organizer-bound and expires
in 20 minutes. Existing author gates, invitation guards, and mail claims still apply.
A generic delivery uses the proposal as its target and has a unique active delivery
index. Failed generic mail must use Retry, which preserves its original snapshot
and provider idempotency key rather than preparing a second root delivery.
