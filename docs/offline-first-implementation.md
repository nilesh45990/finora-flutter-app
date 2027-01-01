# Accounts, categories and manual transactions offline

## Setup

1. Apply `finora-server/migrations/20260906_offline_sync_operations.sql` to the server database before deploying the server.
2. Deploy the server and install the Android or iOS app.
3. Sign in online once and allow the initial snapshot to finish. Settings → Offline sync shows pending changes and sync errors.

The app stores the snapshot in a per-user SQLCipher database. The random database key is kept in platform secure storage. Existing app-lock settings control the lock screen. Offline launch requires a previously provisioned device with its local session intact.

## Behavior

- Accounts, categories and transaction lists read from the local snapshot. Supported account and category edits and manual income, expense and account transfers write locally and queue sync operations.
- Local changes and their outbox entries commit together. Manual transaction changes adjust local account balances. A pending deletion can be undone before upload.
- Sync runs after a local change, on app resume, periodically while the app is running, or via Settings → Offline sync. The server stores idempotent operation receipts and checks record versions before applying edits.
- A conflicting record pauses the queue. The sync screen can discard all pending local changes after downloading the current server copy. Review or record any needed changes before discarding. An operation already received by the server remains there.
- Signing out closes the vault and retains its encrypted data and pending changes. Signing into the same account online opens it again. Account deletion removes the current device's vault.
- Linked goal and liability postings, recurring transactions, imports, AI features, billing, and other server-only screens retain their online flows. Dashboard aggregate metrics and budgets still require the server. Android and iOS are supported for the vault.

## Manual verification

1. Sign in online, open Offline sync and confirm the queue is empty.
2. Enable airplane mode. Create an account and category, then add, edit and delete a manual transaction. Check the account balance and undo deletion.
3. Restart the app while offline. Confirm the lists and pending changes remain available.
4. Reconnect and use Sync now. Check the web app for the same records and balances, then confirm the queue is empty.
5. Interrupt a sync and retry. Confirm the server has one copy of each created record.
6. Edit the same record on the web and offline. Confirm sync reports a conflict and preserves the local change until you choose how to recover.
