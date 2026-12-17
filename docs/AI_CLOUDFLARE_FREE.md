# AQARAK — Workers AI Free setup (staged)
The staging integration has been configured by the owner and verified with actual Arabic/English responses and synthetic CSV-text analysis. Production remains unapproved; no production deployment is performed.

## Free provider
Choose **Cloudflare Workers AI on Workers Free**, not Workers Paid, AI Gateway prepaid credits, or another paid model. The current free allocation is 10,000 neurons per UTC day shared by Workers AI requests in the account. Cloudflare rejects requests after its free limit, provided the account remains on Workers Free. The application cannot introspect the account billing plan; the owner must verify the plan and never upgrade it without approval. See https://developers.cloudflare.com/workers-ai/platform/pricing/.

Model pinned: `@cf/google/gemma-4-26b-a4b-it` (text and vision model; gateway sends text, with consented bounded file extraction via Workers AI Markdown conversion).
Direct API documentation: https://developers.cloudflare.com/workers-ai/configuration/open-ai-compatibility/.
Token setup: https://developers.cloudflare.com/workers-ai/get-started/rest-api/.

## Manual credential step (owner only)
1. Open https://dash.cloudflare.com/ and use the account that hosts AQARAK. Confirm Workers Free and do not activate billing or prepaid credits.
2. Open **Workers AI → Use REST API → Create a Workers AI API Token**. Restrict the token to the intended account with Workers AI Read/Edit only. Copy the Account ID and token privately. Do not paste the token into GitHub, the browser frontend, a chat, a screenshot, or an email.
3. In the authorized test Supabase project's **Edge Functions → Secrets**, set the following values. Do NOT enable in production yet:
   - `AQARAK_AI_PROVIDER_URL`: `https://api.cloudflare.com/client/v4/accounts/YOUR_ACCOUNT_ID/ai/v1/chat/completions`
   - `AQARAK_AI_MODEL`: `@cf/google/gemma-4-26b-a4b-it`
   - `AQARAK_AI_API_KEY`: the private Workers AI API token
   - `AQARAK_AI_FREE_ONLY`: `true`, only after verifying Workers Free
   - `AQARAK_AI_ALLOWED_ORIGINS`: the exact approved test frontend origin
   - `AQARAK_AI_ENABLED`: `false` until the approved test setup has both migrations and the function; then use `true` only in that test setup.
4. Apply the original phase 1 migration and the additive free-quota migration to the disposable/staging PostgreSQL database after backup and compatibility verification. Deploy the Edge Function only in the approved test environment. Test a non-sensitive Arabic question and English question, authorization denials, quota and error handling; verify usage on Cloudflare and that the account remains free. Do not use the owner's personal account for testing.
5. Revoke/rotate the token if it is ever exposed. To disable AI immediately, set `AQARAK_AI_ENABLED=false` and revoke the token if necessary.

## Fail-closed controls
- Strict HTTPS Cloudflare account endpoint and one pre-approved model, no arbitrary provider URL, query/fragment, alternate model or paid fallback.
- Explicit owner free-plan acknowledgement and activation required.
- 30 provider attempts per UTC day across all AQARAK users, atomically enforced in PostgreSQL, plus existing per-actor limit (10/min and 50/day). Failed provider attempts count; no automatic retries or paid fallback. The shared limit is deliberately conservative and is not a conversion into exact neurons.
- At most 8,000 UTF-8 bytes of conversation and 600 output tokens per request. Cloudflare account-level free allocation remains the final hard limit.
- Only the existing authorized admin/manager/employee roles, verified current session and user consent. General mode sends no automatic customer, contract, or finance records, passwords, files or Supabase access tokens. Never paste sensitive information into general chat.
- Cloudflare receives an externally processed prompt only after consent. Ordinary inference content is not used for model training, per Cloudflare's data policy; that is not permission to send private AQARAK records. The additive history migration stores private chat history, supports deliberately scoped deterministic metrics and the browser and native client support TXT/CSV (5 KB), PDF/DOCX/XLSX and JPEG/PNG/WebP (512 KiB) with explicit consent. File conversion reserves two shared quota slots for conversion and inference, uses only the same allowlisted Cloudflare account and reports truncation. PDF/DOCX/XLSX/PNG were verified against the real provider. Unrestricted files and live external search are not supported.
- The hosted staging test with the owner-configured token passed; see STAGING_ACCEPTANCE.md. Cloudflare account billing settings remain under the owner’s control.

Streaming: the gateway now accepts an explicit streaming request and transforms Cloudflare's SSE into bounded NDJSON containing visible answer deltas only, never upstream reasoning or metadata. An incomplete stream is not saved as a final answer. Provider-reported token counts (when provided) accompany the final response; the atomic request cap remains enforced and is not loosened. Hosted staging test returned 14 actual deltas, a valid Arabic arithmetic answer, and usage counts. Browser and native clients consume the stream and save the completed answer.
