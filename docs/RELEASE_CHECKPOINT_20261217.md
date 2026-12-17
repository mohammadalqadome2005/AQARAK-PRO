# Release checkpoint, 17 December 2026 — not a production release

## Read-only hosted audit (verified by Supabase)

Production legacy state revision 39: 21 accounts, 492 properties, 182 deals and 141 payments; designated owner account present. Auth counts: 21 users and 21 identities, no storage buckets or objects at the time of inspection. No changes or logins were performed on production.

Staging: 7 synthetic Auth users; all 27 tables in aqarak_internal have RLS enabled and no direct anon/authenticated table read/write grants. All 24 authenticated public SECURITY DEFINER RPC findings are explicit API entrypoints; catalog inspection confirmed no anonymous execute grant to AQARAK public functions, empty search_path for privileged functions, and server-only push/dispatcher RPCs not executable by normal users. This is not a waiver: role/row authorization tests are required, and Supabase still reports the authenticated SECURITY DEFINER warnings, leaked-password protection disabled and pg_net extension-in-public warning. Staging web push config is active only for the existing bounded window; at audit time there were zero active device subscriptions and zero successful or failed external deliveries. No device notification has been proved.

## Production recovery remains a release blocker

Do not migrate or deploy production until an owner-authorized private backup is proven restorable. Follow Supabase's official [backup/restore guide](https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore). The existing `scripts/backup-production-local.sh` is for the owner's trusted workstation only. Do not reset the database password merely to obtain a backup; stop if the official private access is unavailable. Do not send a connection string, password, dump, or Auth hash through GitHub or chat.

New `scripts/backup-snapshot.sql` is PostgreSQL catalog-driven and transactionally read-only. Run privately via `psql -X -Atq -v ON_ERROR_STOP=1 -f scripts/backup-snapshot.sql` on the source in an approved quiet window and on an isolated restored database. Use the owner's private connection configuration, not connection strings in command history. Save both outputs locally under mode 0600 and compare byte-for-byte. The report includes table name, row count and deterministic row-content digest for AQARAK application tables and selected Auth/storage metadata. Any mismatch is a release blocker; no digest or source records should go to this public repo. Digest equality alone does not prove storage bytes, secrets, platform configuration, grants or Auth sign-in behavior. Compare managed settings and grants separately and do not enable external notifications on a restored copy.

Fixture CI uses this same comparison query on a disposable database. It proves only a fixture restore, not recovery of production.
