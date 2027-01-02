# Accounts, categories and manual transactions offline

## Setup

1. Apply `finora-server/migrations/20260906_offline_sync_operations.sql` to the server database before deploying the server.
2. Deploy the server and install the Android or iOS app.
3. Sign in online once and allow the initial snapshot to finish. To protect the app with a PIN or biometrics, enable Settings → Security → App lock. Settings → Offline sync shows pending changes and sync errors.

The app stores the snapshot in a per-user SQLCipher database. The random database key is kept in platform secure storage. On first launch the app creates a persistent guest vault and opens the dashboard without requiring signup. A signed-in session stays on the device until the user logs out. App lock is optional; when it is on, launch and resume show the local PIN or biometric screen, never the password form. The PIN and biometrics are checked on the device without a network connection.

Enabling app lock opens the lock screen immediately. To open it again, use **Profile → Lock app** or **Settings → Security → Lock app now**. The screen offers email and password for online sign in and the PIN or enabled biometrics for local unlock. Losing connectivity alone does not lock an open app.

## Behavior

Dashboard totals, cash flow, category spending, account summaries, budget spending and safe to spend are calculated on the device by `lib/offline/local_reports.dart`. Its rules must match the server's daily rollups. Budget settings, upcoming bills and the next income date used by these figures come from the last server copy.

The encrypted vault also saves server responses for goals, liabilities, budgets, recurring schedules, profile details, notifications, health score and insights. A sync or an online change marks saved responses as outdated. The app then downloads a new copy and uses the saved one only if the server cannot answer. Until a local change syncs, the health score and insights do not include it. These features still require the server for changes.

- Accounts, categories and transaction lists read from the local snapshot. Supported account and category edits and manual income, expense and account transfers write locally and queue sync operations.
- Local changes and their outbox entries commit together. Manual transaction changes adjust local account balances. A pending deletion can be undone before upload.
- Sync runs after a local change, on app resume, periodically while the app is running, or via Settings → Offline sync. The server stores idempotent operation receipts and checks record versions before applying edits.
- A conflicting record pauses the queue. The sync screen can discard all pending local changes after downloading the current server copy. Review or record any needed changes before discarding. An operation already received by the server remains there.
- The PIN is checked on the device against a salted PBKDF2 hash in platform secure storage. Five wrong attempts pause PIN entry for 30 seconds, and each further wrong attempt lengthens the pause up to one hour. Restarting the app does not reset the limit.
- Connection failures, timeouts and server errors keep the saved session. Only an explicit invalid or revoked refresh token ends the cloud session and opens the login page. The PIN and pending changes remain for the same account.
- Signing out, signing in to another account or reinstalling the app removes the PIN.
- Signing out closes the cloud vault, retains its encrypted data, and returns the device to a guest session. Sign in to the same account online to open the cloud vault again. Account deletion removes the current device's vault.
- Guest users can add accounts, categories, transactions and budgets entirely offline. AI coaching, chat, billing and cloud backup ask the user to sign in instead of failing silently.
- After a guest signs in, local rows move to the new account. If that account already has cloud data, the app asks whether to merge or replace the local copy.
- Linked goal and liability postings, recurring transactions, imports, AI features, billing, and other server-only screens retain their online flows. Android and iOS are supported for the vault.

## Manual verification

1. Sign in online, open Offline sync and confirm the queue is empty.
2. Enable airplane mode. Create an account and category, then add, edit and delete a manual transaction. Check the account balance and undo deletion.
3. Restart the app while offline. Confirm the lists and pending changes remain available.
4. Reconnect and use Sync now. Check the web app for the same records and balances, then confirm the queue is empty.
5. Interrupt a sync and retry. Confirm the server has one copy of each created record.
6. Edit the same record on the web and offline. Confirm sync reports a conflict and preserves the local change until you choose how to recover.
