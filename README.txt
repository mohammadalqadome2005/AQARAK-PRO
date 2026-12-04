AQARAK PRO | عقارك — V7

OFFICIAL PUBLIC URL: https://aqarak-pro.pages.dev/
SOURCE OF TRUTH: https://github.com/mohammadalqadome2005/AQARAK-PRO
Production branch: main. Test changes before merging. The older GitHub Pages address is not the public sharing URL.

CLOUDFLARE PAGES — EXISTING PROJECT aqarak-pro
- If Git-connected: confirm the repository above in Cloudflare > Workers & Pages > aqarak-pro > Settings > Build. Production branch main; automatic production deployments enabled. Framework preset None; build command python3 scripts/prepare_pages.py; output directory dist; repository root. Leave CLOUDFLARE_DEPLOY_MODE unset. Cloudflare publishes accepted main commits.
- If originally created by Direct Upload: keep the existing project and URL. In GitHub Settings > Secrets and variables > Actions, set repository variable CLOUDFLARE_DEPLOY_MODE=direct, and repository secrets CLOUDFLARE_ACCOUNT_ID and CLOUDFLARE_API_TOKEN (Cloudflare Pages Edit, limited to the appropriate account). Run AQARAK Cloudflare Pages production from Actions for the initial deployment. Subsequent main commits run browser/PWA tests, bundle public assets, deploy and verify. Never commit credentials or send them in chat.
- Do not enable both publishing methods. The production workflow verifies exact deployed file hashes. Public live smoke and live authenticated verification now target the official Cloudflare domain. A green deployment verification is required to claim that the new version is live.

AUTHENTICATION: Supabase provides cloud authentication and scoped data access for admin, manager, employee, accountant and customer. The legacy agent account is merged with employee. Test credentials belong in private GitHub Actions secrets only. Use synthetic information for this academic project.

FEATURES: CRM, follow-ups, appointments, commissions and payouts, expenses, cash flow, printable contracts and receipts, CSV exports, analytics, property search and comparison, map search by area, local notifications, rule-based assistant, light/dark theme, signup, PWA, and role-specific dashboards.

COMMISSION POLICY: sale 2%, rent 50% of one monthly rent, once per contract. New employee deals default to 30% of total commission, 70% office. Manager can change future employee share (0–95%); older stored shares are preserved. Accountant can disburse only the proportional collected employee share, less prior payouts. Financial page is cash basis, not full accounting/tax/payroll compliance.

LIMITS: Academic demonstration, not commercially certified. No actual bank transfers, validated market prediction model, exact property geocodes, background push notifications, legal approval of contracts, full bilingual UI, native XLSX/PDF generation, verified recovery process or comprehensive commercial security certification. External property photos are illustrative; use synthetic records only. Cloudflare deployment and live authentication on the new domain must be verified separately.
