# PARABOLA report relay

A Cloudflare Worker at `https://reports.puzzlebox.dev/report` that receives
the app's "Report a problem" submissions and emails them to the maintainer.

- Reports are anonymous unless the person types a reply address.
- The maintainer's address is a Cloudflare secret (`REPORT_TO`), never in this repo.
- The sender's IP is used only as the rate-limit key (3 reports a minute per IP)
  and is never stored or put in the email.
- No npm dependencies. Tests: `npm test` (Node 20+).

## Deploy (one time)

1. **Verify your inbox.** Cloudflare dashboard → `puzzlebox.dev` → **Email** →
   **Email Routing**: enable it, add your inbox under **Destination addresses**, and
   click the link in the verification email. On the free plan the Worker can
   only send to verified destinations.
2. **Let the domain send.** In the same **Email** area, onboard `puzzlebox.dev` as a
   sending domain (Email Service / Email Sending) and accept the DNS records it
   adds. The Worker sends as `reports@puzzlebox.dev`; no mailbox is needed.
3. **Log in, set your inbox, deploy**, from this folder:

   ```sh
   npx wrangler@4 login
   npx wrangler@4 secret put REPORT_TO     # paste your verified inbox address
   npm run deploy
   ```

   The deploy creates the `reports.puzzlebox.dev` DNS record and certificate.
4. **Check it**:

   ```sh
   curl -sS -X POST https://reports.puzzlebox.dev/report \
     -H 'content-type: application/json' \
     -d '{"kind":"problem","version":"relay test","message":"Relay test, no action needed."}'
   ```

   Expect `{"success":true}` and an email titled "PARABOLA problem report (relay test)".
   If it fails, `npx wrangler@4 tail` shows the error code
   (e.g. `E_RECIPIENT_PLAN_RESTRICTED` means the inbox isn't verified yet,
   `E_SENDER_DOMAIN_NOT_CONFIGURED` means step 2 isn't done).

## Changing things

- Rate limit: `[[ratelimits]]` in `wrangler.toml` (period must be 10 or 60 seconds).
- Another inbox: `npx wrangler@4 secret put REPORT_TO` again; no redeploy needed.
- A fork can send its reports elsewhere by building the app with
  `--dart-define=PARABOLA_REPORT_ENDPOINT=https://…`.
