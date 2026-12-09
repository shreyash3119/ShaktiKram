# Settings fixes

1. **Profile**: Edit opens a dialog (name, date of birth, height, weight, level). Saved as a new `profile_versions` version on the phone (name inside `preferences`); the hub shows the saved values.
2. **Backup card** removed from the Settings hub (still on Data & sync).
3. **Security** page: PIN (4-6 digits, salted hash, 5 wrong tries block for 30 s), app lock, fingerprint, lock-after delay.
4. **Clear data**: fingerprint (or the phone's screen lock if none is enrolled) plus the PIN. It first syncs, and it refuses to clear while any change is unsynced.
5. **Workout reminder time** is one setting shared by Settings and the real reminders; training days are chosen on the Workout page.
6. **Notifications**: workout, leave-for-gym, supplements, water, weekly check-in and sync reminders all repeat (daily/weekly) so they keep firing without opening the app. Exact alarms are requested where Android allows.
7. **Workout defaults** (rest time, rep range, warm-up, rest sound/vibration) are saved and used by the workout screens.
8. **Sync**: Server address card (Test connection, Save, Use built-in), statuses Up to date / Syncing / Pending / Offline / Failed, last sync time, pending count, Sync now. The login session survives an address change.
9. **Data safety**: no migration deletes data; clearing only removes synced data.

Not verified: nothing here was compiled or run. Known limits: a changed data address applies after an app restart; Android decides when background work runs, so syncing is automatic only while the app is running; battery optimisation can delay alarms.

## Sign-in refused after the address change

- The data calls (`api_pull_changes` and the others) now send nothing when there is no saved sign-in (the client would otherwise fall back to the public key). When the server answers 401 the session is renewed once and the call repeated once. The saved session and the local data are never cleared by this.
- A refused sign-in is a separate sync result: the message names the cause (expired and not renewable / account is not the owner / no sign-in / token rejected) and says the data is safe on the phone.
- Automatic sync rounds back off 1, 2, 4 ... up to 30 minutes while the sign-in is refused. Sync now, coming back to the app, a new sign-in, or a successful check clears the back-off.
- Settings > Data & sync > Server address has **Check sign-in**: renews the token and calls an owner-only function, then shows the server's reason. Test connection now requires the right service (Supabase Auth, or the ShaktiKram health JSON), and a 401/403 is no longer shown as reachable.
