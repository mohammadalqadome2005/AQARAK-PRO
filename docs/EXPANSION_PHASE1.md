# AQARAK expansion — phase 1 (staged, NOT production-ready)

Base: existing main revision 4c9c70f7f64f1c77a0863591fc2283a4e682d304.
No data migration or account changes are made by preparing this branch. Existing Supabase v5 actor,
catalog, commission ledger, customer identity, PWA, and visual design are retained. The new migration
creates seven private relational tables **in the same database** plus four narrowly authorized RPCs.
No old records are imported, duplicated, rewritten, or classified as actual contracts automatically.

## Implemented code
- Managers create projects and link existing properties, using existing unit prices/status.
- Managers create a single repayment plan for a pre-existing deal. Existing sale value is fixed;
  rent requires explicitly confirmed total because the legacy deal amount is monthly rent.
  An investment is a sale-linked investment contract; this is not a full independent investment ledger.
- Monthly/quarterly/yearly installment schedules; exact JOD fils allocation; planned down payment;
  partial receipts; remaining/late balances; customer-owned contracts, employee-owned deals,
  manager/accountant financial view. Existing office-wide manager scope is preserved (one office
  observed). Add multi-office identity scoping before supporting more offices.
- Collection records are distinct from the legacy **commission** receipts; never add both to
  office profit. Archive retains fully paid, ended contracts. Printing/PDF uses existing browser
  print, and is explicitly a summary, not a legally certified contract.
- Optional general chat Edge Function uses a real OpenAI-compatible HTTPS provider if explicitly
  configured; no fake answers, no automatic DB context, no model credentials in the frontend.
  The existing local property assistant stays unchanged. Conversation context lives in the open
  modal only; it is not durable. No web search, streaming, or attachments are claimed.
- UI entries in office home, contract/property/finance/analytics views, customer home and AI views.

## Deployment gates
1. Run isolated PostgreSQL acceptance tests (tests/expansion-phase1.sql) against a disposable database
   named aqarak_expansion_test. Tests deliberately refuse any other database. Run Node tests and the
   original browser regression suite on test fixtures. Validate real schema compatibility in an
   isolated environment; test concurrent requests, account isolation, archive and retries.
2. Obtain a restorable private database backup before applying the additive migration. Verify
   pre/post record counts & integrity; do not touch the personal account or existing credentials.
3. Apply migration on Supabase only after isolated tests pass. Deploy the Edge Function only after
   choosing an approved provider with an explicitly confirmed free quota/billing arrangement.
   Configure secrets server-side: AQARAK_AI_PROVIDER_URL (full HTTPS chat-completions endpoint),
   AQARAK_AI_MODEL, AQARAK_AI_API_KEY, AQARAK_AI_ALLOWED_ORIGINS, AQARAK_AI_ENABLED=true.
   Do not ship secrets in the client or repository. A per-actor server-side request quota limits usage to 10 requests/minute and 50/day. The subsequent free-provider migration additionally caps AQARAK globally at 30 attempts/day and requires explicit Workers Free configuration; see [AI_CLOUDFLARE_FREE.md](AI_CLOUDFLARE_FREE.md). Keep disabled without affirmative configuration.
4. Review the existing legacy customer/account scoping, verify no personal/financial data is exposed
   to system administrators, then test with authorized non-personal test accounts only.
5. Only after these gates pass, merge and publish to the existing Cloudflare deployment.
   This branch is not an authorization to deploy or enable a paid provider.

## Unfinished from the requested expansion
Full independent portfolio CRUD, project editing/images/reservations, custom schedules, contract
document uploads and legally reviewed templates/state editing, durable idempotency across modal
closure, integrated finance/BI drill-downs and exports, CRM support tickets, advertising,
real-time messaging/attachments/voice/read, WebRTC, push/notification scheduler, client profile,
native Flutter Android/iOS, persisted AI history, streaming, approved data tools and web/file
analysis, and English localization of the added UI require subsequent implementation.
No claim of end-to-end 100% completion is made.
