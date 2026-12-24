#!/usr/bin/env bash
#
# 3x-ui-yt-ads — YouTube ad blocking at the DNS level for the AdGuard Home
# that ships with a 3X-UI stack (post-install one-liner).
#
# What it does:
#   1) subscribes AdGuard Home to the kboghdady YouTube ad blocklist
#      (googlevideo/doubleclick/googlesyndication ad-serving hostnames);
#   2) adds a video-safe allowlist (s.youtube.com + the googlevideo video
#      nodes from the project's ignore.list) so playback keeps working;
#   3) verifies blocking/passing with DNS queries and prints a summary.
#
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/Anton98567/3x-ui-yt-ads/main/install.sh | bash
#   AGH_PASS='***' bash -c "$(curl -fsSL https://raw.githubusercontent.com/Anton98567/3x-ui-yt-ads/main/install.sh)"
#
# Commands: apply (default) | remove | status
# Env:      AGH_URL (default http://127.0.0.1:3000)
#           AGH_USER (default admin), AGH_PASS (prompted if unset)
#
# Notes:
#   - idempotent: re-running "apply" is safe;
#   - the list can not remove ads stitched into the video stream itself
#     (server-side ad insertion) - no DNS blocker can; pair with a client-side
#     blocker (uBlock Origin / SponsorBlock) for full effect;
#   - rollback: run "remove", or restore the auto-made AdGuardHome.yaml backup.
#
set -euo pipefail

AGH_URL="${AGH_URL:-http://127.0.0.1:3000}"
AGH_USER="${AGH_USER:-admin}"
BLOCKLIST_NAME="YouTube Ads (kboghdady)"
BLOCKLIST_URL="https://raw.githubusercontent.com/kboghdady/youTube_ads_4_pi-hole/refs/heads/master/youtubelist.txt"
IGNORE_URL="https://raw.githubusercontent.com/kboghdady/youTube_ads_4_pi-hole/master/ignore.list"
CMD="${1:-apply}"

say()  { printf '\033[1;32m[*]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[x]\033[0m %s\n' "$*" >&2; exit 1; }

command -v curl >/dev/null || die "curl is required"
command -v python3 >/dev/null || die "python3 is required"

# --- credentials -------------------------------------------------------------
if [[ -z "${AGH_PASS:-}" && "$CMD" != "status" ]]; then
  if [[ -r /dev/tty ]]; then
    read -rsp "AdGuard Home password for '${AGH_USER}' (${AGH_URL}): " AGH_PASS < /dev/tty || true
    echo
  fi
fi
if [[ -n "${AGH_PASS:-}" ]]; then
  export AGH_AUTH_HEADER="Basic $(printf '%s:%s' "$AGH_USER" "$AGH_PASS" | base64 | tr -d '\n')"
else
  export AGH_AUTH_HEADER=""
fi
export AGH_URL

curl_api() {  # curl_api <curl args...>
  local hdr=()
  [[ -n "$AGH_AUTH_HEADER" ]] && hdr=(-H "Authorization: ${AGH_AUTH_HEADER}")
  curl -fsS --max-time 30 "${hdr[@]}" "$@"
}

# --- preflight ---------------------------------------------------------------
code=$(curl -s -o /dev/null -w '%{http_code}' \
  ${AGH_AUTH_HEADER:+-H "Authorization: ${AGH_AUTH_HEADER}"} "$AGH_URL/control/status" || true)
[[ "$code" == "200" ]] || die "AdGuard Home API not reachable/auth failed (HTTP ${code}) at ${AGH_URL}. Set AGH_USER/AGH_PASS/AGH_URL."

say "AdGuard Home OK at ${AGH_URL} (command: ${CMD})"

# --- config backup (only for apply/remove) ------------------------------------
if [[ "$CMD" == "apply" || "$CMD" == "remove" ]]; then
  for cfg in /opt/AdGuardHome/AdGuardHome.yaml /etc/adguardhome/AdGuardHome.yaml /home/AdGuardHome/AdGuardHome.yaml; do
    if [[ -f "$cfg" && -w "$(dirname "$cfg")" ]]; then
      bak="${cfg}.bak-ytads-$(date +%Y%m%d-%H%M%S)"
      cp -a "$cfg" "$bak" && say "config backup: ${bak}"
      break
    fi
  done
fi

# --- engine (filter list + allow rules) --------------------------------------
case "$CMD" in
  apply|remove|status)
    python3 - "$CMD" "$BLOCKLIST_NAME" "$BLOCKLIST_URL" "$IGNORE_URL" <<'PYEOF'
import base64, json, os, re, sys, urllib.request, urllib.error

cmd, name, list_url, ignore_url = sys.argv[1:5]
AGH = os.environ["AGH_URL"].rstrip("/")
AUTH = os.environ.get("AGH_AUTH_HEADER", "")

def api(path, payload=None):
    data = json.dumps(payload).encode() if payload is not None else None
    method = "POST" if payload is not None else "GET"
    req = urllib.request.Request(AGH + path, data=data, method=method)
    if AUTH:
        req.add_header("Authorization", AUTH)
    if data is not None:
        req.add_header("Content-Type", "application/json")
    with urllib.request.urlopen(req, timeout=30) as r:
        body = r.read().decode()
    # note: some AGH endpoints reply plain text ("OK ...") instead of JSON
    try:
        return json.loads(body) if body.strip() else {}
    except json.JSONDecodeError:
        return {"_raw": body.strip()}

def fmt_rules(text):
    """Build video-safe allow rules.

    IMPORTANT (lesson learned 2026-12-24): googlevideo.com hostnames rotate
    between ads and video constantly. Blocking them by hostname breaks playback
    even with ignore.list allow tokens (37 tokens vs thousands of live hosts).
    Safe mode = allow the whole googlevideo.com family; the blocklist then only
    kills doubleclick/googlesyndication/adservice-style ad hosts.
    """
    rules = [
        "@@||s.youtube.com^$important",
        "@@||googlevideo.com^$important",
        "@@||googleusercontent.com^$important",
        "@@||ytimg.com^$important",
        "@@||ggpht.com^$important",
    ]
    return rules, 0

def ours(rule):
    # our allow rules (safe-mode family allowlist + s.youtube.com) all look like @@||domain^$important
    return rule in (
        "@@||s.youtube.com^$important",
        "@@||googlevideo.com^$important",
        "@@||googleusercontent.com^$important",
        "@@||ytimg.com^$important",
        "@@||ggpht.com^$important",
    ) or (rule.startswith("@@/(") and "googlevideo" in rule and rule.endswith("/$important"))

st = api("/control/filtering/status")
filters = st.get("filters") or []
user_rules = st.get("user_rules") or []

if cmd == "status":
    for f in filters:
        print(f"  filter id={f.get('id')} rules={f.get('rules_count')} enabled={f.get('enabled')} {f.get('name')}")
    print(f"  user_rules: {len(user_rules)} (ours: {sum(1 for r in user_rules if ours(r))})")
    sys.exit(0)

if cmd == "remove":
    hit = [f for f in filters if f.get("url") == list_url]
    if hit:
        api("/control/filtering/remove_url", {"url": list_url})
        print(f"  removed blocklist '{name}'")
    else:
        print(f"  blocklist '{name}' not present - nothing to remove")
    kept = [r for r in user_rules if not ours(r)]
    if kept != user_rules:
        api("/control/filtering/set_rules", {"rules": kept})
        print(f"  removed {len(user_rules) - len(kept)} allow rule(s)")
    api("/control/filtering/refresh", {"whitelist": False})
    sys.exit(0)

# --- apply ---
if any(f.get("url") == list_url for f in filters):
    print(f"  blocklist '{name}' already subscribed")
else:
    r = api("/control/filtering/add_url", {"url": list_url, "name": name, "whitelist": False})
    print(f"  blocklist '{name}' added: {r}")

raw = urllib.request.urlopen(ignore_url, timeout=30).read().decode()  # noqa: keep upstream reachable check
new_rules, ntok = fmt_rules(raw)
print(f"  safe-mode allow rules prepared: {len(new_rules)} (googlevideo/youtube families)")

added = [r for r in new_rules if r not in user_rules]
merged = user_rules + added
if added:
    api("/control/filtering/set_rules", {"rules": merged})
    print(f"  allow rules added: {len(added)} (total user_rules: {len(merged)})")
else:
    print("  allow rules already in place")

api("/control/filtering/refresh", {"whitelist": False})
st = api("/control/filtering/status")
fl = [f for f in (st.get("filters") or []) if f.get("url") == list_url]
print(f"  blocklist rules loaded: {fl[0].get('rules_count') if fl else '?!'}")
PYEOF
    ;;
  *)
    die "unknown command '${CMD}' (use: apply | remove | status)"
    ;;
esac

# --- DNS verification ---------------------------------------------------------
if [[ "$CMD" == "apply" ]]; then
  # flush AGH cache first: stale 0.0.0.0 answers would cause false FAILs
  curl_api -X POST "$AGH_URL/control/cache_clear" -o /dev/null || warn "cache_clear failed (non-fatal)"
  say "verifying DNS (against 127.0.0.1:53)..."
  python3 - <<'PYEOF'
import socket, struct

def resolve(name, server="127.0.0.1"):
    q = struct.pack(">HHHHHH", 0x1234, 0x0100, 1, 0, 0, 0)
    for lbl in name.strip(".").split("."):
        q += bytes([len(lbl)]) + lbl.encode()
    q += b"\x00" + struct.pack(">HH", 1, 1)
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.settimeout(4)
    try:
        s.sendto(q, (server, 53))
        data, _ = s.recvfrom(2048)
    except Exception:
        return None
    finally:
        s.close()
    qd, an = struct.unpack(">HH", data[4:8])
    off = 12
    for _ in range(qd):
        while data[off] != 0:
            off += 1 + data[off]
        off += 5
    ips = []
    for _ in range(an):
        if data[off] & 0xC0 == 0xC0:
            off += 2
        else:
            while data[off] != 0:
                off += 1 + data[off]
            off += 1
        rtype, rclass, ttl, rdlen = struct.unpack(">HHIH", data[off:off + 10])
        off += 10
        rdata = data[off:off + rdlen]
        off += rdlen
        if rtype == 1 and rdlen == 4:
            ips.append(".".join(str(b) for b in rdata))
    return ips

BLOCK = ["googleads.g.doubleclick.net", "pagead2.googlesyndication.com", "ad.doubleclick.net"]
PASS = ["s.youtube.com", "www.youtube.com", "manifest.googlevideo.com"]
ok = True
for n in BLOCK:
    ips = resolve(n)
    blocked = ips is None or not ips or "0.0.0.0" in ips
    print(f"   {'OK ' if blocked else 'FAIL'} BLOCK {n:45s} -> {ips}")
    ok = ok and blocked
for n in PASS:
    ips = resolve(n)
    good = bool(ips) and "0.0.0.0" not in ips
    print(f"   {'OK ' if good else 'FAIL'} PASS  {n:45s} -> {ips}")
    ok = ok and good
print("   verification:", "PASSED" if ok else "FAILED")
raise SystemExit(0 if ok else 1)
PYEOF
  say "done. YouTube ad hostnames are now blocked for every client using this DNS/DoH."
  warn "reminder: ads served from googlevideo.com (including SSAI) are NOT blocked in safe mode;"
  warn "blocking googlevideo hostnames breaks playback (they rotate between ads and video)."
  warn "for full effect pair with uBlock Origin + SponsorBlock on devices."
elif [[ "$CMD" == "remove" ]]; then
  curl_api -X POST "$AGH_URL/control/cache_clear" -o /dev/null || true
  say "removed. allow rules and blocklist dropped (other filters untouched)."
fi
