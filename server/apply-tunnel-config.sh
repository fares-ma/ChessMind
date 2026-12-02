#!/usr/bin/env bash
set -euo pipefail

DOMAIN="chess.digitbox.tech"
SERVICE_URL="http://127.0.0.1:8090"
ETC_CF="/etc/cloudflared/config.yml"
USER_CF="/home/fares/.cloudflared/config.yml"
BACKUP_DIR="/home/fares/stacks/chessmind/backups"

mkdir -p "$BACKUP_DIR"
TS="$(date -u +%Y%m%dT%H%M%SZ)"

update_cf_yaml() {
  local target="$1"
  if [[ ! -f "$target" ]]; then
    return 0
  fi
  cp "$target" "${BACKUP_DIR}/$(basename "$target").${TS}.bak"
  python3 - "$target" "$DOMAIN" "$SERVICE_URL" <<'PY'
import sys

path, domain, service = sys.argv[1], sys.argv[2], sys.argv[3]
lines = open(path, "r", encoding="utf-8").read().splitlines(keepends=True)
if any(domain in l for l in lines):
    print(f"{path}: already contains {domain}")
    sys.exit(0)

out = []
inserted = False
for i, line in enumerate(lines):
    if not inserted and "service: http_status:404" in line:
        indent = line[:len(line) - len(line.lstrip())]
        if line.lstrip().startswith("- "):
            out.append(f"{indent}- hostname: {domain}\n")
            out.append(f"{indent}  service: {service}\n")
        else:
            out.append(f"  - hostname: {domain}\n")
            out.append(f"    service: {service}\n")
        inserted = True
    out.append(line)

if not inserted:
    raise RuntimeError(f"Could not find catch-all ingress rule in {path}")

open(path, "w", encoding="utf-8").write("".join(out))
print(f"{path}: inserted ingress for {domain} -> {service}")
PY
}

if [[ $EUID -ne 0 ]]; then
  echo "Run with sudo: sudo bash $0" >&2
  exit 1
fi

update_cf_yaml "$ETC_CF"
update_cf_yaml "$USER_CF"

cloudflared tunnel --config "$ETC_CF" ingress validate
systemctl restart cloudflared
systemctl is-active cloudflared
echo "Cloudflared updated and restarted cleanly."
