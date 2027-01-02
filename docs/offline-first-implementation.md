# Accounts, categories and manual transactions offline

## Setup

1. Apply `finora-server/migrations/20260906_offline_sync_operations.sql` to the server database before deploying the server.
2. Deploy the server and install the Android or iOS app.
3. Sign in online once and allow the initial snapshot to finish. To protect the app with a PIN or biometrics, enable Settings → Security → App lock. Settings → Offline sync shows pending changes and sync errors.

The app stores the snapshot in a per-user SQLCipher database. The random database key is kept in platform secure storage. On first launch the app creates a persistent guest vault and opens the dashboard without requiring signup. A signed-in session stays on the device until the user logs out. App lock is optional; when it is on, launch and resume show the local PIN or biometric screen, never the password form. The PIN and biometrics are checked on the device without a network connection.

Enabling app lock opens the lock screen immediately. To open it again, use **Profile → Lock app** or **Settings → Security → Lock app now**. The screen offers email and password for online sign in and the PIN or enabled biometrics for local unlock. Losing connectivity alone does not lock an open app.

## Behavior

Dashboard totals, cash flow, category spending, account summaries, budget spending and safe to spend are calculated on the device by `lib/offline/local_reports.dart`. Its rules must match the server's daily rollups. Upcoming bills and the next income date used by these figures come from the last server copy when the user is signed in.

The encrypted vault stores accounts, categories, transactions, budgets, goals, liabilities and recurring schedules as records. Signed-in devices download those planning records after the ledger snapshot. Guest and signed-in edits write to the vault first. Signed-in planning changes upload through the existing goal, liability, budget and recurring APIs. The encrypted vault also saves server responses for profile details, notifications, health score and insights. A sync or an online change marks saved responses as outdated. The app then downloads a new copy and uses the saved one only if the server cannot answer. Until a local change syncs, the health score and insights do not include it.

- Accounts, categories, transactions, budgets, goals, liabilities and recurring schedules read from the local vault. Supported edits write locally first. Ledger changes queue sync operations; planning changes upload through the existing REST APIs when a signed-in device is online.
- Local changes and their outbox entries commit together. Manual transaction changes adjust local account balances. Goal contributions also update local goal progress. Liability payments advance the local due date and installment count. A pending deletion can be undone before upload.
- Sync runs after a local change, on app resume, periodically while the app is running, or via Settings → Offline sync. The server stores idempotent operation receipts and checks record versions before applying edits.
- A conflicting record pauses the queue. The sync screen can discard all pending local changes after downloading the current server copy. Review or record any needed changes before discarding. An operation already received by the server remains there.
- The PIN is checked on the device against a salted PBKDF2 hash in platform secure storage. Five wrong attempts pause PIN entry for 30 seconds, and each further wrong attempt lengthens the pause up to one hour. Restarting the app does not reset the limit.
- Connection failures, timeouts and server errors keep the saved session. Only an explicit invalid or revoked refresh token ends the cloud session and opens the login page. The PIN and pending changes remain for the same account.
- Signing out, signing in to another account or reinstalling the app removes the PIN.
- Signing out closes the cloud vault, retains its encrypted data, and returns the device to a guest session. Sign in to the same account online to open the cloud vault again. Account deletion removes the current device's vault.
- Guest users can add accounts, categories, transactions, budgets, goals, liabilities, recurring schedules, goal contributions and liability payments entirely offline. AI coaching, chat, billing and cloud backup ask the user to sign in instead of failing silently.
- The login screen always offers Back to dashboard, including while a sign-in request is waiting or has failed because the connection is slow or unavailable. Returning restores the local guest or saved session so the user can keep using the app offline.
- After a guest signs in, local rows move to the new account. If that account already has cloud data, the app asks whether to merge or replace the local copy.
- Goal contributions and liability payments write to the vault first. They update local goal progress, account balances and liability due dates in the same commit. Signed-in devices upload those transactions through `POST /api/v1/transactions` after accounts, goals and liabilities have synced. Snapshot sync still rejects those destination types, so they stay off that queue. Liability payments stay immutable after they sync. Imports, AI features, billing, and other server-only screens retain their online flows. Android and iOS are supported for the vault.

## Debug vault viewer

Debug builds include Settings → Debug vault. That screen reads the open SQLCipher database and shows every record, outbox item, held transaction, alias, undo row and metadata entry. Copy JSON or Share JSON to inspect the dump outside the app. The database key is not included. The viewer is hidden in release builds.

## Manual verification

1. Sign in online, open Offline sync and confirm the queue is empty.
2. Enable airplane mode. Create an account and category, then add, edit and delete a manual transaction. Check the account balance and undo deletion.
3. Restart the app while offline. Confirm the lists and pending changes remain available.
4. Reconnect and use Sync now. Check the web app for the same records and balances, then confirm the queue is empty.
5. Interrupt a sync and retry. Confirm the server has one copy of each created record.
6. Edit the same record on the web and offline. Confirm sync reports a conflict and preserves the local change until you choose how to recover.
7. In a debug build, open Settings → Debug vault. Confirm the rows you just entered are present, then copy the JSON and check `user_id`, `sync_status` and `updated_at`.
8. Enable airplane mode. Contribute to a goal and record a liability payment. Confirm the account balance, goal progress, contribution history, liability due date and payment history update on the device. Reconnect, sync, and confirm the same movements on the web app.
