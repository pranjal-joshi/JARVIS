# Host UI + LAN HTTPS (phone HUD)

The HUD runs in Docker at http://localhost:3000. To use it from a phone on the same Wi-Fi (the
microphone needs HTTPS), put `scripts/dev/lan-https.mjs` in front of either the Docker UI or a UI
running on the Mac:

1. Generate the self-signed certificate for this Mac's LAN IP (once; re-run with `--force` if the IP changes):

   ```bash
   scripts/dev/make-cert.sh
   ```

   This writes `.certs/lan.key` and `.certs/lan.crt` (git-ignored). The certificate includes the
   Mac's LAN IP, `127.0.0.1` and `localhost` in its SAN.

2. Start a UI on 127.0.0.1:3000. Either keep the Docker UI running, or start the host dev UI:

   ```bash
   cd ui && (set -a; source ../.env; set +a; npm run dev)   # port 3000; needs HUB_TOKEN_WEB
   ```

   The standalone production server is also available (it defaults to port 3001; pass `UI_PORT=3001`
   to the proxy when using it):

   ```bash
   node scripts/dev/serve-ui.mjs --no-build   # serves the last build on port 3001 by default
   ```

3. Start the HTTPS front for the phone. `LAN_ALLOW` is a comma-separated list of exact phone IPs
   allowed to connect; `UI_PORT` must match the UI process above (it also proxies `/v1/events` to the
   hub on port 8700):

   ```bash
   LAN_ALLOW='192.168.1.42' node scripts/dev/lan-https.mjs   # UI_PORT defaults to 3000
   # or, with serve-ui.mjs on its default port:
   LAN_ALLOW='192.168.1.42' UI_PORT=3001 node scripts/dev/lan-https.mjs
   ```

4. On the phone open `https://<mac-lan-ip>:3443`, accept the certificate warning, and add the HUD
   to the home screen if useful.

The proxy adds the web token server-side, so anyone who can reach port 3443 with an allowed IP can
approve actions. Keep `LAN_ALLOW` tight to your phone's IP and stop the proxy when not testing.
