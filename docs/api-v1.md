# API v1

The `/api/v1` API accepts either the application's signed session cookie or a scoped API key for the current conference. Send an API key as `Authorization: Bearer <key>`. API keys expire six months after creation, are displayed once, and can be revoked from the account that created them. Magic-link tokens and passkey assertions are not bearer credentials.

Browser clients using a session cookie must send the Rails CSRF token on `PUT`, `PATCH`, and `POST` requests. Bearer-authenticated requests do not need a CSRF token.

Reviewers generate and revoke reviewer keys at `/reviewer/api_keys`. Passkey-elevated owners and organizers can use that same page to inspect the redacted reviewer surface and issue reviewer-scoped keys; they manage organizer keys separately at `/organizer/api_keys`. A key has exactly one access level: reviewer keys cannot call organizer endpoints, and organizer keys do not implicitly call reviewer endpoints. Removing every role eligible for the key's surface immediately makes the key unusable, even before its expiry date.

Responses use JSON and these common errors:

```json
{
  "error": {
    "code": "invalid_rating",
    "message": "The rating is invalid.",
    "details": { "recommendation": ["Recommendation is not included in the list"] }
  }
}
```

- `400` — a required JSON member is absent or has the wrong shape.
- `401` — no active signed session exists, or the supplied API key is invalid, expired, or revoked.
- `403` — the credential lacks the endpoint's conference role, access level, or required passkey elevation.
- `404` — the conference-scoped resource does not exist.
- `409` — rating cannot start because no active rubric exists.
- `422` — the request conflicts with rating or proposal validation.

## Reviewer endpoints

Reviewer endpoints require a current-conference reviewer role or passkey-elevated organizer/owner access. Reviewer API keys issued by an organizer expose exactly the reviewer serializer and never inherit organizer fields. Organizer API keys do not grant reviewer endpoint access.

List the proposals available to a reviewer:

```sh
curl --fail-with-body \
  -H "Accept: application/json" \
  -H "Authorization: Bearer $IDSW_API_KEY" \
  https://cfp.idsw.dev/api/v1/reviewer/proposals
```

### `GET /api/v1/reviewer/proposals`

Returns the active rubric and every submitted proposal assigned to the current reviewer, split by final review state:

```json
{
  "rubric": {
    "id": 7,
    "name": "Program rubric",
    "committee_comments_enabled": true,
    "criteria": [{ "id": 11, "name": "Clarity", "description": "Is it clear?" }],
    "levels": [{ "id": 21, "label": "Strong", "score": 4, "description": "Compelling" }]
  },
  "proposals": {
    "unreviewed": [{ "id": 31, "assignment_id": 41, "assignment_status": "assigned" }],
    "reviewed": [{ "id": 32, "assignment_id": 42, "assignment_status": "submitted" }]
  }
}
```

`reviewed` contains only submitted, immutable reviews. `unreviewed` contains assigned, in-progress, and conflicted assignments so the response accounts for the complete shared pool. Each proposal includes content fields, track, format, audience level, tags, reviewer-visible custom answers, and the current reviewer's rating. When blind review is enabled, `supporting_links` is empty. Reviewer JSON never includes speaker profiles, speaker or co-speaker names and email addresses, organizer-only answers, or organizer notes.

If there is no active rubric, `rubric` is `null` and both lists are empty.

### `PUT /api/v1/reviewer/proposals/:proposal_id/rating`

Creates or partially updates the current reviewer's draft rating. A new rating returns `201`; an update returns `200`.

### `POST /api/v1/reviewer/proposals/:proposal_id/rating/submit`

Applies the supplied partial update and submits the rating. A newly created rating returns `201`; an existing draft returns `200`. Submission makes the review and its scores immutable.

Both rating operations accept:

```json
{
  "rating": {
    "recommendation": "accept",
    "private_notes": "Visible only to this reviewer in this API",
    "committee_comments": "Visible to the committee when enabled",
    "scores": {
      "11": 21,
      "12": 21
    }
  }
}
```

Save a draft rating with a reviewer key:

```sh
curl --fail-with-body \
  --request PUT \
  -H "Accept: application/json" \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer $IDSW_API_KEY" \
  --data '{
    "rating": {
      "recommendation": "accept",
      "private_notes": "Strong practical proposal",
      "scores": { "11": 21, "12": 21 }
    }
  }' \
  https://cfp.idsw.dev/api/v1/reviewer/proposals/31/rating
```

`scores` is an object keyed by criterion ID with rubric-level IDs as values. Omitted score keys keep their existing value, which permits partial draft updates.

## Organizer endpoints

Organizer endpoints require an `owner` or `organizer` role for the current conference. Session-cookie authentication also requires passkey elevation. An organizer API key acts as the elevated credential, so bearer-authenticated requests do not require a separate passkey assertion.

### Schedule endpoints

Schedules are conference-scoped. Use `/api/v1/organizer/schedules` for `GET`, `POST`, `GET /:id`, `PATCH /:id`, and `DELETE /:id`. A schedule has a required `name`. Deleting a schedule deletes its rails and items.

Use nested rails at `/api/v1/organizer/schedules/:schedule_id/rails`. Rails support the same CRUD operations and require `{ "rail": { "content": "Room A", "starts_at": "2026-11-21T08:00" } }`. Times are interpreted in the conference timezone. New or retimed rails must start on a five-minute boundary with zero seconds and subseconds. A rail belongs to exactly one schedule and cannot be read through another schedule URL.

Use nested items at `/api/v1/organizer/schedules/:schedule_id/rails/:schedule_rail_id/items`. Items support list, show, create, update, and delete. The item payload accepts `content`, `duration_minutes`, `buffer_before_minutes`, `buffer_after_minutes`, and an optional reviewed `proposal_id`. New or retimed items require a duration of at least five minutes and five-minute duration and buffer steps; zero buffers are valid. Linked proposals set the title and duration from the proposal and its session format. Items are recalculated in chronological rail order after changes. Move an item one position with `POST .../items/:id/move` and a JSON integer `{ "offset": -1 }` or `{ "offset": 1 }`; strings, fractions, and other JSON types return `invalid_move` without a change. Existing legacy values are returned without rounding and can receive non-timing edits, moves, and recalculation; a timing edit must meet the current rule.

Schedule responses include rails and items on schedule show. Item responses include `position`, start and end times, duration, buffers, and `proposal_id`. Invalid records return `422` with `invalid_schedule` or `invalid_schedule_item`; a missing nested resource returns `404`; an item, proposal, rail, or schedule from another conference or schedule is not accessible.

List all proposals with an organizer key:

```sh
curl --fail-with-body \
  -H "Accept: application/json" \
  -H "Authorization: Bearer $IDSW_API_KEY" \
  https://cfp.idsw.dev/api/v1/organizer/proposals
```

### `GET /api/v1/organizer/proposals`

Returns the active rubric and current-conference proposals ordered by most recent update. Each proposal includes the primary speaker profile and email, co-speakers, supporting links, every custom answer with its visibility, proposal review state, and the authenticated organizer's own `rating` when one exists. An organizer can submit a complete replacement for their submitted rating. The rating keeps its ID and submitted state, and the system records the before and after values in the audit log. Use the optional exact `status` query parameter (`draft`, `submitted`, or `withdrawn`) to filter the list.

Each proposal also includes `organizer_decision`, the stored final organizer decision: `pending`, `accepted`, or `rejected`. `pending` means that the organizer has not made a final decision. This field is independent of `review_state`, reviewer assignments, rating status, and rating recommendation. A submitted rating does not make a final organizer decision.

### `GET /api/v1/organizer/submitters`

Returns one primary speaker profile for each speaker with at least one `submitted` proposal in the current conference. Each submitter includes their contact/profile fields and a compact list of their submitted proposals. Draft-only and withdrawn-only speakers are not submitters.

Each compact proposal includes `id`, `title`, `track`, `session_format`, and `organizer_decision` with the same values and meaning as the organizer proposal endpoint. All submitted proposals for that profile in the current conference remain in the list, including accepted and rejected proposals. Drafts, withdrawn proposals, and proposals from other conferences are excluded. The submitter `id` is the canonical speaker profile ID; `name` comes from that profile and `email` comes from its user. Co-speakers are not separate submitters.

To derive a voucher list of unique submitters who await a final organizer decision and have no accepted submitted talk:

1. Fetch `GET /api/v1/organizer/submitters` with a credential for the current conference.
2. Keep each submitter with at least one proposal whose `organizer_decision` is `pending`.
3. Exclude each submitter with any proposal whose `organizer_decision` is `accepted`.
4. Deduplicate by submitter `id`, then take `name` and `email`. Count these profiles, not their proposals.

For a saved response named `submitters.json`, this deterministic `jq` command produces the count and contact list:

```sh
jq '[.submitters[]
  | select(any(.proposals[]; .organizer_decision == "pending"))
  | select(all(.proposals[]; .organizer_decision != "accepted"))]
  | unique_by(.id)
  | {count: length, submitters: map({id, name, email})}' submitters.json
```

A profile with multiple pending proposals counts once. A profile with both pending and accepted proposals is excluded. A rejected-only profile is excluded. A profile with pending and rejected proposals remains eligible. To count all submitters with pending proposals, including those with an accepted talk, omit step 3 and the second `select`. Do not infer a final decision from a rating or from `review_state`.

### Organizer rating endpoints

- `PUT /api/v1/organizer/proposals/:proposal_id/rating`
- `POST /api/v1/organizer/proposals/:proposal_id/rating/submit`

These have the same request, response, status, and validation contract as reviewer ratings. The rating belongs to the authenticated organizer. Only submitted proposals can be rated; a draft or withdrawn proposal returns `422`. An organizer can use either endpoint to change their submitted rating directly. The request can include a partial update; the stored rating must still have a recommendation and one score for every active criterion. The rating keeps its ID and `submitted` state. Each successful submitted-rating change records the actor and full before and after values in the audit log.

The first rating request creates an organizer-owned `ReviewerAssignment` when needed and records one `review_assignment.created` audit event. Later updates reuse that assignment and do not repeat the creation event.

## Rating validation

The API and HTML review form use the same `ReviewWriter` and domain models. Validation is exact:

- `recommendation`, when present, must be one of `accept`, `lean_accept`, `discuss`, `lean_reject`, or `reject`.
- Every supplied criterion ID must identify an active criterion on the assignment's rubric.
- Every supplied level ID must belong to that same rubric.
- `committee_comments` must be blank unless the assignment rubric enables committee comments.
- Final submission requires a recommendation and exactly one score for every active rubric criterion.
- Conflicted assignments cannot be rated.
- Submitted reviewer ratings and their scores cannot be changed or deleted. A passkey-elevated organizer or organizer API key can change only that organizer's own submitted rating.
- Reviewer assignments and organizer-created rating assignments remain conference-scoped and can target only submitted proposals.
