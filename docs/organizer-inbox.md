# Organizer inbox and VAPID push

The organizer inbox reads email delivered to one configured address per conference.
Set the address in **Organizer → Inbox → Inbox settings**. The address must already
receive mail through Resend. It accepts all mail to that address. Blank stops new
imports. Changing the address does not move or delete existing mail.

The inbox has search by sender or subject, personal unread state, a safe HTML view,
and protected attachment downloads. External images, scripts, styles, and forms
are removed from the HTML view. The wide-screen view places the message list beside
the reader. Small screens stack the panels. Opening a message does not change read
state; use **Mark read** or **Mark unread**.

## Server settings

Set these variables in the server environment.

| Variable | Purpose |
| --- | --- |
| `RESEND_API_KEY` | Resend key for sending email. The app also uses it for receiving mail unless you set a separate key. |
| `RESEND_WEBHOOK_SECRET` | Signing secret from the Resend webhook details page. |
| `VAPID_PUBLIC_KEY` | This app's public Web Push key. |
| `VAPID_PRIVATE_KEY` | This app's private Web Push key. Keep it secret. |
| `VAPID_SUBJECT` | Contact URI, such as `mailto:organizer@example.com`. |

Generate a separate VAPID key pair for this app. Keep the private key and
Resend secrets in your secret manager. The browser receives only the public key.
Use `RESEND_RECEIVING_API_KEY` to set a separate key for receiving mail.

## Resend webhook

After this code is deployed:

1. Save the receiving address in Inbox settings.
2. Add a webhook in Resend with URL
   `https://your-host.example/webhooks/resend` using your public hostname.
3. Select only `email.received`. Copy its signing secret into the protected server
   setting above and redeploy so the app can verify the requests.
4. Use **Import existing email** to load messages that arrived before the webhook.
   Historical imports do not send push alerts.

The endpoint verifies the raw request body using Svix HMAC-SHA256 signatures and
a five-minute timestamp tolerance. The Resend email ID has a unique database index.
A webhook retry cannot create another message or another notification work row.
Routing prefers the envelope `received_for` field and falls back to `to` for older
payloads. Only configured addresses enter the inbox. Unknown addresses are ignored;
the manual historical import can recover their messages after configuration.

Bodies and attachments are fetched in the background using the Receiving API.
Body retrieval requests CID image references instead of large inline base64 images.
Downloads use HTTPS, verified public IP addresses, pinned DNS results, and size and
time limits. Each attachment is limited to 40 MiB, with 50 MiB total and 100 files
per message. Import failure keeps any fetched text readable and can be retried.
Saved attachment metadata excludes temporary download URLs. Attachment downloads
in the app require organizer access and are served as file downloads.

Every 15 minutes, `ReconcileInboxJob` finds missing mail and recovers pending
imports and notification work. The manual import scans all received mail metadata
and imports only messages for the configured address. Scheduled sync also scans all pages, so a newer successful webhook cannot hide
older missing messages. The app saves an activation time when the receiving address
is set or changed. Messages received before that time do not send push alerts,
including messages found by scheduled sync. A queued page stops if the address changes. A provider ID already owned by another conference is never
moved between conferences.

## Organizer notifications

Each organizer must open Inbox settings and choose **Enable notifications on this
device**. The permission request runs from that button gesture. Subscriptions are
bound to the organizer, conference, and current elevated session. Sign-out, session
expiry, or role removal stops new alerts. Sign in and enable again for a new session.
A push send checks current session and role access again. Already-read messages do
not send a delayed alert. Expired provider endpoints are removed.

Only a generic notification and an internal message path leave the app. Sender,
subject, email body, and attachment details are not in the push payload. Clicking
opens the protected message route and requires normal organizer access. No private
page or email is cached by the service worker. The inbox also disables Turbo page
snapshots and browser response caching.

On iPhone or iPad, add the site to the Home Screen, open it there, and enable
notifications. Browser and operating-system permissions still apply. Keep the
VAPID pair stable. After a key rotation, devices must subscribe again; old key
subscriptions are removed when the app tries to use them.

Speaker Communications messages save the configured receiving address as
`Reply-To`. The review page shows it. Changing the address requires a new review.
Retries preserve that saved address. Replies can be written inside the inbox. The compose form is above the conversation.
It accepts Markdown and requires a review before sending. The review shows the
recipient, subject, reply address, and original message below the reply. Sending
uses the existing outbox and retry controls. Repeating the same reviewed send does
not queue another email. A review expires after 20 minutes and is invalid if the
body, original message, recipient, or sender settings change.

The app uses the original Reply-To address when present, or its From address.
It supports one recipient for a reply. It sets `Re:`, `In-Reply-To`, and `References`
for email client threading. Incoming messages and organizer replies with matching
message references appear together in the reader. The original message is quoted
as safe text; attachments are not forwarded. Replies are limited to 20,000
characters; quoted original text is shortened after 100,000 characters.

## Phone installation and offline use

The homepage has an IDSW Talk icon and an Add to Home Screen control. Supported
browsers can show their install prompt. Other browsers show menu instructions.
On iPhone or iPad, use Safari, tap Share, then Add to Home Screen. The manifest
includes 192-pixel and 512-pixel icons, a separate maskable icon, and an Apple
180-pixel icon. The installed app opens the homepage in standalone mode.

The service worker registers during normal visits without asking for notification
permission. It caches only a fixed list of public icons and the offline page.
Email, attachments, authenticated pages, and reply drafts are not saved in that
cache. Offline navigation shows a reconnect page. Replies require a connection;
they are not queued in the browser or sent automatically after reconnection.
Enable notifications separately in Inbox settings. Existing home-screen shortcuts
may need to be removed and added again to show the new icon.

## Verification

Run `bin/ci` as described in [Local CI](local-ci.md). It clears receiving and VAPID
credentials in addition to sending credentials. Tests use synthetic mail,
mocked provider transports, and browser subscription stubs. Do not use production
mail or send live notifications for tests. A mock cannot prove delivery to a real
phone; an operator can perform that final device check after configuring keys.

Sources: [Resend reply threading](https://resend.com/docs/dashboard/receiving/reply-to-emails),
[Resend receiving webhooks](https://resend.com/docs/dashboard/receiving/create-receiving-webhook),
[Resend email content](https://resend.com/docs/dashboard/receiving/get-email-content),
[Resend body formats](https://resend.com/docs/api-reference/emails/retrieve-received-email),
[Svix signature verification](https://docs.svix.com/receiving/verifying-payloads/how-manual),
[Web Push library](https://github.com/pushpad/web-push), and
[Apple Web Push](https://developer.apple.com/documentation/usernotifications/sending-web-push-notifications-in-web-apps-and-browsers).
