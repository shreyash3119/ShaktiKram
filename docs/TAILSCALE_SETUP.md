# Syncing away from home with Tailscale

The app keeps every record on the phone and works fully offline. Tailscale only gives the phone a private way to reach the laptop from anywhere, so the app can sync whenever the laptop and the backend are on. Nothing is opened to the public internet.

Ports used (defaults): Supabase API `54321` (local CLI), reports service `8000`. Only the Tailscale network can reach them.

## 1. Laptop

1. Install Tailscale (tailscale.com/download) and sign in. Note the laptop's name, e.g. `my-laptop.tailnet-name.ts.net`, and its address (`tailscale ip -4`, starts with `100.`).
2. In the Tailscale admin console, turn on **MagicDNS** and **HTTPS Certificates**.
3. Start Supabase (`supabase start`) and the reports service bound to all interfaces: `uvicorn app.main:app --host 0.0.0.0 --port 8000` (from `backend/fastapi`).
4. Publish both over HTTPS, inside your tailnet only (not `funnel`):
   - `tailscale serve --bg --https=443 http://127.0.0.1:54321`
   - `tailscale serve --bg --https=8443 http://127.0.0.1:8000`
   Check with `tailscale serve status`. The addresses are then `https://my-laptop.tailnet-name.ts.net` (data) and `https://my-laptop.tailnet-name.ts.net:8443` (reports).
5. Firewall: no inbound rule is needed for the serve method. Do not forward 54321 or 8000 on your router.

## 2. Phone

1. Install Tailscale from the Play Store, sign in with the same account, and turn the VPN on.
2. Open ShaktiKram, go to Settings > Data & sync > Server address.
3. Enter the two addresses above, tap **Test connection** (both lines should say it connected), then **Save**.
4. Restart the app once so the new data address is used. You stay signed in and local data is untouched.

If you prefer no HTTPS, the data address can be `http://100.x.y.z:54321` and the reports address `http://100.x.y.z:8000` (allowed because 100.64.0.0/10 is private). HTTPS is recommended.

## 3. Everyday use

- Turn on the laptop, start Supabase and the reports service, switch Tailscale on on both devices. The app syncs by itself within a minute while it is open, or tap **Sync now**.
- Off or away: keep logging as usual. Changes wait on the phone (the pending count shows how many) and are sent later without duplicates.
- The sync reminder (Settings > Notifications) nudges you only while changes are waiting.

## 4. If it does not connect

- Tailscale VPN on in both places? `tailscale status` on the laptop should list the phone.
- Services running? Open `https://<laptop>.ts.net/auth/v1/health` and `https://<laptop>.ts.net:8443/api/v1/health` in the phone browser.
- Laptop asleep? Tailscale cannot wake it.
- Android battery settings: set ShaktiKram and Tailscale to "Unrestricted" so sync and reminders are not held back.
