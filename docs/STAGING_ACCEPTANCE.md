# AQARAK staging verification — 2026-12-17

Scope: separately created Supabase project `AQARAK-PRO-STAGING` (project cost quoted $0/month). Production and `main` were not changed. The existing legacy schema was recreated without copying any operational records. All eleven expansion migrations applied successfully in hosted PostgreSQL. The temporary, proof-gated QA endpoint was retired by replacing its implementation with HTTP 410; no test credential is in this repository.

## Observed hosted acceptance

| Area | Outcome |
| --- | --- |
| Auth and authorization | Seven actual Supabase Auth sign-ins with synthetic, confirmed accounts; six active accounts covering all five roles; disabled account denied by app RPC; anonymous denied; admin denied financial endpoint. |
| Provider | Cloudflare Workers AI returned HTTP 200 for actual Arabic and English prompts; answer source `general-model`; actual CSV-content sum 10 + 20 returned `30`; actual PDF, DOCX, XLSX and PNG synthetic files each returned the expected numeric value 42. Private history search and own-only deletion were also verified. Customer forbidden (403), consent missing rejected (400), private history saved and cross-employee access rejected; scoped metrics queried separately. |
| Financial operations | Hosted RPCs: project, unit links, contract sum exactly 100.005 JOD (fils-precision), receipt replay idempotency, unauthorized payment denied, scoped contracts, document download and cross-customer denial; independent portfolio investment and customer isolation. |
| Collaboration | Actual REST RPCs: private chat, attachment, scoped events, support ticket resolution, campaign visibility and opt-out; WebRTC signaling allowed participants, denied unrelated user, scrubbed SDP after end. |
| Realtime | Actual hosted WebSocket join and PostgreSQL change observed by the intended recipient; other customer received no change. Corrected Phoenix v1 join_ref and presence config; initial fixture had joined before replication was ready, then verified successful event after join. |
| Existing regression | Previous public CI web isolated tests and Android/iOS builds succeeded. Native assistant additions and the protocol fix need the new CI run; physical device and cross-network media still required. |

Staged synthetic DB checksum prior to expansion operations: revision 1, 7 fake legacy account rows and 2 deals. A read-only official state check returned revision 39, 21 accounts, 492 properties, 182 deals, 141 payments, and the personal account still present. No production credentials, password hashes, records or private Cloudflare key stored in the repository.

The hosted test proves actual API/auth/provider/realtime operation of the stated checks, not an unrestricted guarantee. Intentionally private tables have RLS enabled and no direct client policy; scoped authenticated RPCs are security-definer entrypoints and the hosted advisors flag them (22 warnings); their explicit identity/role/record checks were exercised but should be reviewed before production release. The staging-only pg_net transport is restricted from anon/authenticated. No leaked-password protection was changed; the hosted advisor flagged it.

## Release gates still open
- Deploy browser/mobile **staging** frontend with the exact staging configuration and run true user journeys including Arabic/English, complete all native parity and device tests. No official publish.
- WebRTC actual audio/video across independent networks, including failure under restrictive NAT; no paid TURN service authorized. Native and browser background push actual delivery, secure scheduler, VAPID/APNs/FCM configuration outstanding. Browser local notification delivery is not equivalent to background push.
- AI accepts small TXT/CSV (5 KB), PDF/DOCX/XLSX and JPEG/PNG/WebP (512 KiB) with explicit consent, bounded extraction, truncation warnings and two reserved provider slots for conversion plus inference. PDF, DOCX, XLSX and PNG were explicitly tested; other file variants still require individual acceptance. No current web lookup or unsupported live AQARAK records; scoped metrics use deterministic database RPCs. Cloudflare's account billing plan remains owner-controlled; app free-only flag and strict provider/model plus shared capped quota are enforced, not a billing plan introspection API.
- A full encrypted backup of production including Auth and storage with restoration proving row-level equivalence (not solely a fixture restore), final validation, and explicit owner approval remain mandatory for release. The existing fixture backup restoration was exercised successfully in CI.
