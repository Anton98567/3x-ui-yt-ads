# 3x-ui-yt-ads

Post-install one-liner that turns **YouTube ad blocking at the DNS level** on for the
AdGuard Home that ships with a 3X-UI stack (Auto-Deploy: xHTTP + Hysteria2 + split routing).

It subscribes AdGuard Home to the community-maintained
[kboghdady/youTube_ads_4_pi-hole](https://github.com/kboghdady/youTube_ads_4_pi-hole) blocklist
(~16k ad-serving `googlevideo.com` / `doubleclick` / `googlesyndication` hostnames) and adds a
**video-safe allowlist** so playback keeps working.

## Quick start

Run right after the panel install:

```bash
curl -fsSL https://raw.githubusercontent.com/Anton98567/3x-ui-yt-ads/main/install.sh | bash
```

Non-interactive (scripting / auto-deploy):

```bash
AGH_USER='admin' AGH_PASS='<PASSWORD>' bash -c "$(curl -fsSL https://raw.githubusercontent.com/Anton98567/3x-ui-yt-ads/main/install.sh)"
```

The script prompts for the AdGuard Home password if `AGH_PASS` is not set
(`/dev/tty` prompt — safe with `curl | bash`).

## What it does

1. **Backup** — copies `AdGuardHome.yaml` to `AdGuardHome.yaml.bak-ytads-<timestamp>` before touching anything.
2. **Blocklist** — subscribes `youtubelist.txt` (updated daily upstream; AdGuard Home refreshes it every 24h).
3. **Allowlist** (protects playback):
   - `@@||s.youtube.com^$important` — blocking `s.youtube.com` breaks playback;
   - a regex allow rule built from the 37 googlevideo **video-node** tokens in the project's
     `ignore.list` — these nodes must never be blocked.
4. **Verification** — DNS checks against `127.0.0.1:53`:
   ad hostnames → `0.0.0.0`, `s.youtube.com` / `www.youtube.com` → real IPs.

## Commands

| Command | Effect |
|---|---|
| `apply` (default) | add blocklist + allowlist, verify (idempotent) |
| `status` | show filters and user rules |
| `remove` | drop the blocklist and its allow rules, keep everything else |

## Environment

| Variable | Default | Meaning |
|---|---|---|
| `AGH_URL` | `http://127.0.0.1:3000` | AdGuard Home API address |
| `AGH_USER` | `admin` | API user |
| `AGH_PASS` | (prompt) | API password |

## What it does NOT do (honest limits)

- **Server-side ad insertion (SSAI)** — ads stitched into the video stream itself — **cannot be
  blocked by any DNS method**, here or anywhere. Those ads will still appear in some videos.
- Devices that bypass your DNS (hard-coded DNS, DoH to a third party) are not covered.
- New ad hostnames reach the upstream list with a day or two of delay.

For full effect pair this with client-side blockers: **uBlock Origin** (or uBO Lite on Chrome) +
**SponsorBlock**, or alternative clients (FreeTube / NewPipe / SmartTube / yt-dlp).

## Rollback

```bash
bash install.sh remove          # clean removal via API
# or restore the backup:
#   cp AdGuardHome.yaml.bak-ytads-<timestamp> AdGuardHome.yaml && systemctl restart AdGuardHome
```

## Requirements

- `curl`, `python3` (standard on Ubuntu/Debian);
- AdGuard Home reachable at `AGH_URL` (its DNS is the resolver used by the stack).

## License

MIT. Blocklist data belongs to
[kboghdady/youTube_ads_4_pi-hole](https://github.com/kboghdady/youTube_ads_4_pi-hole) —
consider buying the author a coffee.
