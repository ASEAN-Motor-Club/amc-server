# ASEAN City on amc-peripheral

The public entry point is https://game.aseanmotorclub.com. Cloudflare should target
`amc-peripheral` with HTTPS to the origin, WebSockets enabled and no cache rules
overriding origin responses. nginx terminates TLS using ACME and proxies the game
to a single Node 22 process on `127.0.0.1:8089`. The process serves the client,
injects the same-origin multiplayer endpoint and owns all 100 slots across rooms.
A static copy of the client would start offline.

## Install or update

The normal peripheral deployment installs the unit, nginx configuration and
`aseancity-install` command. Until the first upload the service is skipped and
the site returns 503. Subsequent infrastructure deploys keep the installed build.
No ZIP, game source or credentials belong in this public repository.

Build in the private game checkout. Use a trusted release that passes the
game's own package verification. The following example uses the shared Mac queue.

```sh
SITE_ORIGIN=https://game.aseanmotorclub.com python3 tools/agent-queue.py build npm run package:release
zip="dist/make-it-to-the-top-sea-$(node -p 'require("./package.json").version').zip"
digest=$(shasum -a 256 "$zip" | cut -d ' ' -f1)
ssh -T root@amc-peripheral "aseancity-install $digest" < "$zip"
```

The installer verifies the SHA-256 in transit, stages the whole client and server
under `/var/lib/aseancity-releases/<digest>`, atomically switches the `current`
symlink and restarts the service. It checks the status API, game page and readiness
before reporting success. A failed startup restores the previous release. Installing
or rolling back interrupts connected players. Save the printed digests and remove
obsolete release directories manually when they are no longer needed.

```sh
ssh root@amc-peripheral 'aseancity-install --rollback PREVIOUS_SHA256'
ssh root@amc-peripheral 'systemctl status aseancity && journalctl -u aseancity -n 30'
curl -fsS https://game.aseanmotorclub.com/api/v1/status
```

Verify `maxPlayers` is 100. Open the site, select Play, and check that the
WebSocket request to `/multiplayer` upgrades and the player count rises. The game
uses client-owned physics and saves. The ZIP is private, but the game is open to
visitors by default. Set a password before the first upload for a private playtest.

nginx limits login attempts per connecting IP. When Cloudflare proxies the site,
configure a per-visitor rate limit on `POST /login` there as well, since several
players may share a proxy IP at the origin.

## Operations

The unprivileged service writes its SQLite databases in `/var/lib/aseancity`.
Back up this directory separately. Changing releases never rolls back database
contents. The optional root-owned `/etc/aseancity.env` (mode 0600) accepts systemd
environment assignments for `SERVER_PASSWORD`, `SERVER_NAME`, `SHARED_TRAFFIC`,
`API_TOKEN` and `WEBHOOKS`. Restart the service after changes. See
`/var/lib/aseancity-releases/current/docs/DEDICATED_SERVER.md` for event filters,
signing and retries. Use distinct random credentials. The unit fixes the bind
address, port, game serving and player cap.

Only status and OpenAPI are public under `/api/`. The proxy strips bearer tokens.
Management is disabled until an API token is configured. Use an SSH tunnel for
administration, including admission control before maintenance.

```sh
ssh -N -L 127.0.0.1:18089:127.0.0.1:8089 root@amc-peripheral
# In a separate terminal with API_TOKEN set
curl -fsS -H "Authorization: Bearer $API_TOKEN" http://127.0.0.1:18089/api/v1/players
```

## AMC Discord

The community bot edits a separate board in Motor Town’s status channel and
relays World Chat through the ASEAN City game chat channel. The local launcher
uses the private release’s embedding API. It exposes status, a limited roster
and inbound chat on loopback port 7013. It sends signed events to the bot on
loopback port 7012. Neither port needs an nginx route or an open firewall port.

The first startup creates a root-only credential file under
`/var/lib/aseancity-discord`. The two systemd units read it directly. No
management token is needed. Keep `amc-discord` reserved in any additional
`WEBHOOKS` settings. Private shifts, photo posts and job receipts are excluded.
Older releases show Discord replies as server messages prefixed with
`[Discord]`. New releases use native Discord labels and a sharing notice.

Check `curl -fsS http://127.0.0.1:7012/healthz` and
`curl -fsS http://127.0.0.1:7013/api/v1/status` on the host. The deploy workflow
checks both and activates the bot if the receiver was not already running.

## Check changes in amc-server

```sh
python3 -B -m unittest discover -s machines/amc-peripheral/aseancity
nix eval --raw '.#nixosConfigurations.amc-peripheral.config.systemd.units."aseancity.service".text'
nix eval --raw .#nixosConfigurations.amc-peripheral.config.system.build.toplevel.drvPath
```
