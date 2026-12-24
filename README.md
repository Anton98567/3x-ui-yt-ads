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
3. **Allowlist — SAFE MODE (video first)**:
   - `@@||s.youtube.com^$important`;
   - `@@||googlevideo.com^`, `@@||googleusercontent.com^`, `@@||ytimg.com^`, `@@||ggpht.com^`
     — the whole video-serving families are allowed.

   ⚠️ **Why the whole `googlevideo.com` family is allowed:** googlevideo hostnames rotate
   between ad and video duty constantly. Blocking them by hostname breaks playback —
   proven on production 2026-12-24 (videos stopped loading until the list was removed).
   An `ignore.list`-based allow token set does NOT help: 37 curated tokens vs thousands
   of live rotating hosts. Consequence: ads served *from* googlevideo (incl. SSAI) are
   not DNS-blocked; the list still kills doubleclick/googlesyndication/adservice ad hosts.
4. **Verification** — DNS checks against `127.0.0.1:53`:
   ad hosts (`doubleclick`/`googlesyndication`) → `0.0.0.0`; `s.youtube.com`,
   `www.youtube.com`, `manifest.googlevideo.com` → real IPs.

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

- **Ads served from `googlevideo.com` — including server-side ad insertion (SSAI)** — are
  **not blocked in safe mode**. Blocking googlevideo hostnames reliably breaks video
  playback (they rotate), so this is a deliberate trade-off: playback works, some ads remain.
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
