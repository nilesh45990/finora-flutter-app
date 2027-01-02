# Offline-first ownership

## Scope

This inventory defines the target behavior for the Flutter app. The current app reads and writes financial data through HTTP APIs. The local database, unlock flow and sync protocol are future work. The web app can continue using the existing server APIs.

After the first online sign-in and initial download, the device should serve ordinary financial screens and accept supported edits offline. The server remains responsible for validating and storing synchronized changes, serving the web app and restoring data on another device. Unsynced changes exist only on the device until sync succeeds.

## Feature inventory

| Feature | Offline reads | Offline writes | Server responsibility |
| --- | --- | --- | --- |
| Accounts | List, details, balances | Create and edit; defer destructive deletion until dependency rules are defined | Validate ownership and linked accounts, reconcile balances |
| Transactions | List, search, detail, filters | Create, edit and soft-delete supported manual entries; transfers must update both sides atomically | Validate amounts, references, transfer rules and linked records; preserve idempotency |
| Categories | List and selection | Create and edit user categories; defer deletion until references are handled | Own system categories and validate hierarchy and references |
| Budgets | Definitions, period spending and remaining amounts | Create, edit and delete in the local vault | Validate periods and category ownership; deliver server alerts |
| Goals | Definitions, progress and contribution history | Create, edit and delete definitions and contributions in the local vault | Validate linked financial operations and derive progress |
| Liabilities | Details, payment and adjustment history | Create, edit and close basic details, and record payments in the local vault; defer balance adjustments | Validate repayment rules and linked transactions |
| Recurring payments | Schedules stored in the local vault | Create, edit, pause, skip and delete schedules locally; automatic posting stays with the server | Existing scheduler owns actual postings and reminders; prevent duplicate occurrences |
| Dashboard and reports | Compute from local financial data for supported periods | None | Serve web reporting and reconcile calculation rules |
| Health score and insights | Show previously synced results with their last update time | Defer read/dismiss actions initially | Generate canonical insights and AI narratives; refresh results online |
| Profile | Cached display preferences and profile | Local device preferences only initially | Account identity and profile updates, email and password changes |
| Notifications | Show cached inbox and preferences | Defer inbox and preference changes initially | Deliver notifications and own read/dismiss state |
| SMS imports | Show cached review items if available | Defer confirmation initially | Existing import flow validates and creates transactions; retain duplicate protection |
| AI chat and document scans | Show cached history where available | Require connection for generation, scanning and draft confirmation initially | Process requests, enforce consent, entitlements and credits |
| Subscription and billing | Show last verified entitlement with timestamp | Require online verification for purchases and changes | Authoritative entitlements, payments and store verification |
| Authentication and recovery | Unlock a provisioned vault locally | Device unlock and lock settings only | Signup, verification, sign-in, token refresh, password recovery and account deletion |
| Exports | Defer initially; later generate only from complete local data | None | Existing server exports remain available online |
| Investments | No offline scope yet | None | Flutter screen is currently a coming-soon page |

## Calculation and sync boundaries

- Use integer minor units for local monetary calculations. Confirm currency, date boundaries and rounding against server behavior before migrating reports.
- Treat account balances as derived from opening balances and applicable transactions. Transfers and linked goal or liability operations need atomic changes across affected records. Check credit-card semantics against the server before enabling them offline.
- Preserve server rules for linked transactions. Liability payment transactions currently cannot be edited or deleted through the transaction endpoints.
- Write supported mutations and their outbox operations in the same local transaction. The server validates ownership and business rules on upload. Use stable operation IDs, record versions and a server change cursor when designing sync.
- Keep server-generated data separate from local projections. Recurring projections must never create actual transactions independently of the server scheduler in the first release.
- A server session expiring pauses sync. A provisioned user can still unlock their local vault. New devices require online authentication and a download.
- Keep each user's vault isolated. Before logout or local deletion, surface pending changes and provide a way to sync or explicitly discard them. Account deletion remains an online operation.
- Display whether data is pending, stale or incomplete. A first download must cover the dependencies needed for local calculations before a screen claims its totals are complete.

## First delivery slice

1. Provision an encrypted per-user database after online sign-in and download categories, accounts and transactions with their references.
2. Read account and transaction lists locally. Compare balances and transaction totals with the server for the same data and reporting period.
3. Enable offline manual income and expense creation, then editing and soft deletion. Queue each change atomically. Add transfers after both account sides and reconciliation are verified.
4. Sync the queued operations and pull server changes before declaring the slice complete. Verify restart, interrupted sync, duplicate upload and conflicting edits.

## Existing code to review

- `lib/services/auth_api.dart` and `lib/services/app_lock_service.dart` contain current session storage and app locking. Local vault unlock needs a separate design from server authentication.
- `lib/services/dashboard_api.dart` contains transaction and dashboard API calls. `lib/services/accounts_api.dart` contains account calls.
- `../finora-server/src/modules/transactions/transactions.service.ts` and `transactions.repository.ts` contain transaction validation and linked writes.
- `../finora-server/docs/reporting-periods.md` documents reporting date behavior. `../finora-server/finora_schema.sql` defines current server tables and relationships.

## Decisions for later steps

Choose the encryption integration and migration strategy in Step 2. Define the unlock threat model and recovery policy in Step 3. Specify identifiers, versioning, conflict resolution, deletion retention and initial download completeness when designing the sync protocol. These are proposed boundaries and do not change existing API contracts.
