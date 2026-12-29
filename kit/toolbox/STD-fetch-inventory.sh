#!/usr/bin/env bash
# STD-fetch-inventory.sh  (ST-00, input A01)
# Run this in a normal terminal on YOUR computer (not in a session). It does three things over SSH:
#   1. copies STD-proxmox-inventory.sh to the Proxmox host,
#   2. runs it there (read-only) for the VM ids,
#   3. fetches the result as A01_infra-inventory.txt into CTX-A_planning/00_inputs/.
# Host, user, key and VM ids are NOT in the kit: they are in a file outside the project (default ~/.lab-release/hosts.conf).
# The key is a COPY inside ~/.lab-release/keys/ (mode 600), never the original of ~/.ssh and never inside the project folder.
#
#   STD-fetch-inventory.sh --setup <original-key-file>   once: makes ~/.lab-release, copies the key, writes a template config
#   STD-fetch-inventory.sh                               shows the plan only (nothing is run)
#   STD-fetch-inventory.sh --yes                         runs the plan
#   options: -c <config>  --force (replace a non-empty A01, the old one is saved as .bak)  --full (long inventory)
#
# Config (shell syntax):
#   PVE_TARGET="root@<host>"       PVE_KEY="$HOME/.lab-release/keys/<copy>"
#   PVE_DIR="/root/flow"           PVE_VMIDS="101 102 103"
#   optional, if the Proxmox host is only reachable through a jump host (local ProxyCommand, nothing is run on the jump host):
#   PVE_VIA="<user>@<jump host>"   PVE_VIA_KEY="$HOME/.lab-release/keys/<copy of the jump key>"
# Safety: refuses a key that is inside the project, a key with open permissions, a missing config.
# A01 holds real addresses: read it once, keep it in 00_inputs, never copy it into the repo.
# Exit codes: 0 ok, 2 usage or config problem, 3 refused, 4 ssh/scp failed.
set -euo pipefail
export LC_ALL=C
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONF="$HOME/.lab-release/hosts.conf"; YES=0; FORCE=0; FULL=0; SETUP=""
while [ $# -gt 0 ]; do
  case "$1" in
    --setup) SETUP="${2:-}"; [ -n "$SETUP" ] || { echo "ERROR: --setup needs the key file" >&2; exit 2; }; shift 2 ;;
    -c) CONF="${2:-}"; shift 2 ;;
    --yes) YES=1; shift ;;
    --force) FORCE=1; shift ;;
    --full) FULL=1; shift ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "ERROR: unknown option: $1" >&2; exit 2 ;;
  esac
done

ROOT=""; d="$HERE"
while [ "$d" != "/" ]; do [ -d "$d/CTX-A_planning" ] && { ROOT="$d"; break; }; d="$(dirname "$d")"; done
[ -n "$ROOT" ] || { echo "ERROR: lab-release folder not found above $HERE" >&2; exit 2; }
ROOT="$(cd "$ROOT" && pwd -P)"

if [ -n "$SETUP" ]; then
  [ -f "$SETUP" ] || { echo "ERROR: key file not found: $SETUP" >&2; exit 2; }
  LR="$HOME/.lab-release"; mkdir -p "$LR/keys"; chmod 700 "$LR" "$LR/keys"
  DEST="$LR/keys/$(basename "$SETUP")"
  [ ! -e "$DEST" ] || { echo "REFUSED: $DEST exists already" >&2; exit 3; }
  cp "$SETUP" "$DEST"; chmod 600 "$DEST"
  [ ! -e "$CONF" ] || { echo "Key copy: $DEST (mode 600). $CONF exists already: put this path in it yourself (for a jump key: PVE_VIA_KEY, BASE_VIA_KEY)."; exit 0; }
  if [ ! -e "$CONF" ]; then
    cat > "$CONF" << CFG
PVE_TARGET="root@<proxmox-host>"
PVE_KEY="$DEST"
PVE_DIR="/root/flow"
PVE_VMIDS="101 102 103"
# only if the Proxmox host is reached through a jump host (copy its key with --setup too):
#PVE_VIA="<user>@<jump host>"
#PVE_VIA_KEY="$LR/keys/<copy of the jump key>"
# for STD-run-rebaseline.sh (ST-05): the hosts of the lab
BASE_USER="<login on the hosts>"
BASE_KEY="$DEST"
# BASE_HOSTS only if the addresses in A01 are wrong (otherwise the hosts come from A01):
#BASE_HOSTS="<name>=<ip> <name>=<ip>"
#BASE_VIA="<user>@<jump host>"
#BASE_VIA_KEY="$LR/keys/<copy of the jump key>"
CFG
    chmod 600 "$CONF"
  fi
  echo "Key copy: $DEST (mode 600). Config: $CONF"
  echo "Next: edit PVE_TARGET and PVE_VMIDS in $CONF, then run without options to see the plan."
  exit 0
fi

[ -f "$CONF" ] || { echo "ERROR: config $CONF not found (run once with --setup <original-key-file>)" >&2; exit 2; }
PVE_TARGET=""; PVE_KEY=""; PVE_DIR=""; PVE_VMIDS=""; PVE_VIA=""; PVE_VIA_KEY=""
# shellcheck disable=SC1090
. "$CONF"
for v in PVE_TARGET PVE_KEY PVE_DIR PVE_VMIDS; do [ -n "${!v}" ] || { echo "ERROR: $v is empty in $CONF" >&2; exit 2; }; done
case "$PVE_TARGET" in *"<"*) echo "ERROR: PVE_TARGET in $CONF is still the template" >&2; exit 2 ;; esac
keyok() { # keyok <file> -> prints the real path; refuses keys in the project, in ~/.ssh or with open permissions
  [ -f "$1" ] || { echo "ERROR: key file not found: $1" >&2; exit 2; }
  local k; k="$(cd "$(dirname "$1")" && pwd -P)/$(basename "$1")"
  case "$k" in "$ROOT"/*|"$(dirname "$ROOT")"/_archive/*) echo "REFUSED: the key must not be inside the project folder: $k" >&2; exit 3 ;; esac
  case "$k" in "$HOME/.ssh/"*) echo "REFUSED: use a COPY of the key in ~/.lab-release/keys, not the original in ~/.ssh (run --setup)" >&2; exit 3 ;; esac
  [ "$(stat -c %a "$k")" = "600" ] || { echo "REFUSED: key mode must be 600: chmod 600 $k" >&2; exit 3; }
  printf '%s\n' "$k"
}
KR="$(keyok "$PVE_KEY")"
VKR=""
if [ -n "$PVE_VIA" ]; then
  case "$PVE_VIA" in *"<"*) echo "ERROR: PVE_VIA in $CONF is still the template" >&2; exit 2 ;; esac
  [ -n "$PVE_VIA_KEY" ] || { echo "ERROR: PVE_VIA needs PVE_VIA_KEY in $CONF" >&2; exit 2; }
  VKR="$(keyok "$PVE_VIA_KEY")"
fi
case "$PVE_VMIDS" in *[!0-9\ ]*) echo "ERROR: PVE_VMIDS may hold numbers and spaces only" >&2; exit 2 ;; esac
case "$PVE_DIR" in /*) ;; *) echo "ERROR: PVE_DIR must be an absolute path" >&2; exit 2 ;; esac

SCRIPT=""
for c in "$HERE/STD-proxmox-inventory.sh" "$(dirname "$ROOT")/_archive/build-sources/toolbox/STD-proxmox-inventory.sh"; do [ -f "$c" ] && { SCRIPT="$c"; break; }; done
[ -n "$SCRIPT" ] || { echo "ERROR: STD-proxmox-inventory.sh not found" >&2; exit 2; }
OUT="$ROOT/CTX-A_planning/00_inputs/A01_infra-inventory.txt"
if [ -s "$OUT" ] && [ "$FORCE" -ne 1 ]; then echo "REFUSED: $OUT is not empty (use --force, the old file is saved as .bak)" >&2; exit 3; fi
OPT=(-o BatchMode=yes -o StrictHostKeyChecking=accept-new -o IdentityAgent=none -o IdentitiesOnly=yes -i "$KR")
[ -z "$VKR" ] || OPT+=(-o "ProxyCommand=ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o IdentityAgent=none -o IdentitiesOnly=yes -i '$VKR' -W %h:%p '$PVE_VIA'")
FL=""; [ "$FULL" -eq 1 ] && FL="--full "
REMOTE="cd '$PVE_DIR' && bash STD-proxmox-inventory.sh ${FL}$PVE_VMIDS > A01_infra-inventory.txt"
echo "PLAN"
echo "  1. scp $SCRIPT  ->  $PVE_TARGET:$PVE_DIR/   (the directory is created if missing)"
echo "  2. ssh $PVE_TARGET  '$REMOTE'"
echo "  3. scp $PVE_TARGET:$PVE_DIR/A01_infra-inventory.txt  ->  $OUT"
echo "  key (copy): $KR"
[ -z "$VKR" ] || echo "  through jump host $PVE_VIA (key copy: $VKR)"
[ "$YES" -eq 1 ] || { echo "(plan only: add --yes to run it)"; exit 0; }

ssh "${OPT[@]}" "$PVE_TARGET" "mkdir -p '$PVE_DIR'" || { echo "ERROR: ssh failed (step 0)" >&2; exit 4; }
scp "${OPT[@]}" "$SCRIPT" "$PVE_TARGET:$PVE_DIR/" || { echo "ERROR: scp of the script failed" >&2; exit 4; }
ssh "${OPT[@]}" "$PVE_TARGET" "$REMOTE" || { echo "ERROR: the inventory run failed on the host" >&2; exit 4; }
[ ! -s "$OUT" ] || cp -f "$OUT" "$OUT.bak"
scp "${OPT[@]}" "$PVE_TARGET:$PVE_DIR/A01_infra-inventory.txt" "$OUT" || { echo "ERROR: scp of the result failed" >&2; exit 4; }
echo "DONE: $OUT ($(wc -l < "$OUT") lines). Read it once for secrets in free-text descriptions (it is input, not for the repo)."
