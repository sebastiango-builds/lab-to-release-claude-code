#!/usr/bin/env bash
# STD-run-rebaseline.sh  (workflow ST-05)
# Runs the fixed read-only rebaseline STD-rebaseline-facts.sh (next to this script) on every host over SSH.
# A host with its own DIR/rebaseline-<host>.sh (optional, made by split from a command file) gets that file instead.
# The scripts are read from this computer and executed on the host (bash -c, script read from stdin): nothing is copied to the host,
# nothing is left there. The output goes to A12_baseline-<host>.txt on this computer.
# The commands are exactly the ones in the script file. This script changes none of them.
#
#   STD-run-rebaseline.sh run   [-d DIR] [--script FILE] --user USER --key KEYFILE --host NAME=IP [--host NAME=IP ...]
#   STD-run-rebaseline.sh split <command file> [-o DIR]   (optional: own commands per host, sections "##### <host>")
#                               [--via USER@JUMPHOST --via-key KEYFILE] [--only NAME[,NAME]] [--force]
#
#   split   writes DIR/rebaseline-<host>.sh (default DIR = the folder of this script, the step folder, from wherever you start it). Several parts of one host go into one file.
#   run     runs DIR/rebaseline-<host>.sh, or else --script (default STD-rebaseline-facts.sh), for every host: DIR/A12_baseline-<host>.txt
#   --user/--key   login and key file for the hosts (a key file on THIS computer, also with --via)
#   --via/--via-key  the hosts are only reachable through a jump host (for example a firewall): ssh goes through it with a
#                  local ProxyCommand (-W), nothing is run or stored on the jump host; --via-key is the key for the jump host
#   --only         run only these hosts      --force  overwrite existing A12 files
#   --a01 FILE     host list from the Proxmox inventory (default ../00_inputs/A01_infra-inventory.txt) when no host is given on the command
#                  line or in the conf file: name and first IPv4 of every guest that the guest agent reported
#   --conf FILE    values from a file OUTSIDE the project (default ~/.lab-release/hosts.conf), used for everything not given on the
#                  command line: BASE_USER, BASE_KEY (a COPY of the key in ~/.lab-release/keys, mode 600), BASE_HOSTS="host1=192.0.2.1 host2=192.0.2.2",
#                  BASE_VIA, BASE_VIA_KEY. With the file, `run` needs no further option: STD-run-rebaseline.sh run
# Needs: ssh, awk. Hosts are asked with BatchMode (never a password prompt). Commands with "sudo -n" print
# "a password is required" if sudo needs a password, they never wait for input.
# Check afterwards: STD-check-secrets.sh <DIR> --policy keep  (A12 files must not hold secrets).
set -euo pipefail
usage() { sed -n '2,21p' "$0" | sed 's/^# \{0,1\}//'; }
die() { echo "ERROR: $*" >&2; exit 1; }

[ $# -ge 1 ] || { usage >&2; exit 2; }
MODE="$1"; shift
case "$MODE" in -h|--help) usage; exit 0 ;; split|run) ;; *) die "first argument must be split or run" ;; esac

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; SCRIPT="$HERE/STD-rebaseline-facts.sh"
DIR="$HERE"; GEN=""; USERN=""; KEY=""; VIA=""; VIAKEY=""; ONLY=""; FORCE=0; A01=""; BASE_HOSTS=""; HOSTS=(); CONF="$HOME/.lab-release/hosts.conf"
if [ "$MODE" = split ]; then
  [ $# -ge 1 ] || die "split needs the command file"
  GEN="$1"; shift
fi
while [ $# -gt 0 ]; do
  case "$1" in
    -o|-d) [ $# -ge 2 ] || die "$1 needs a value"; DIR="$2"; shift 2 ;;
    --user) [ $# -ge 2 ] || die "--user needs a value"; USERN="$2"; shift 2 ;;
    --key) [ $# -ge 2 ] || die "--key needs a value"; KEY="$2"; shift 2 ;;
    --host) [ $# -ge 2 ] || die "--host needs NAME=IP"; HOSTS+=("$2"); shift 2 ;;
    --via) [ $# -ge 2 ] || die "--via needs USER@HOST"; VIA="$2"; shift 2 ;;
    --via-key) [ $# -ge 2 ] || die "--via-key needs a key file"; VIAKEY="$2"; shift 2 ;;
    --only) [ $# -ge 2 ] || die "--only needs a list"; ONLY="$2"; shift 2 ;;
    --force) FORCE=1; shift ;;
    --script) [ $# -ge 2 ] || die "--script needs a file"; SCRIPT="$2"; shift 2 ;;
    --conf) [ $# -ge 2 ] || die "--conf needs a file"; CONF="$2"; shift 2 ;;
    --a01) [ $# -ge 2 ] || die "--a01 needs a file"; A01="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

if [ "$MODE" = run ] && [ -f "$CONF" ]; then
  BASE_USER=""; BASE_KEY=""; BASE_HOSTS=""; BASE_VIA=""; BASE_VIA_KEY=""
  # shellcheck disable=SC1090
  . "$CONF"
  [ -n "$USERN" ] || USERN="$BASE_USER"
  [ -n "$KEY" ] || KEY="$BASE_KEY"
  [ -n "$VIA" ] || VIA="$BASE_VIA"
  [ -n "$VIAKEY" ] || VIAKEY="$BASE_VIA_KEY"
  if [ "${#HOSTS[@]}" -eq 0 ] && [ -n "$BASE_HOSTS" ]; then read -r -a HOSTS <<< "$BASE_HOSTS"; fi
  for k in "$KEY" "$VIAKEY"; do
    [ -n "$k" ] || continue
    case "$k" in "$HOME/.ssh/"*) die "use a COPY of the key in ~/.lab-release/keys, not the original in ~/.ssh: $k" ;; esac
  done
fi

if [ "$MODE" = run ] && [ "${#HOSTS[@]}" -eq 0 ]; then
  # no hosts given anywhere: take name and first IPv4 of every guest from the Proxmox inventory (A01, guest agent part)
  [ -n "$A01" ] || A01="$DIR/../00_inputs/A01_infra-inventory.txt"
  if [ -s "$A01" ]; then
    mapfile -t HOSTS < <(awk '
      /^===== GUEST /      { n = $0; sub(/.* name: /, "", n); sub(/ =====.*/, "", n); name = n; got[name] = 0; ing = 0; next }
      /^### guest agent: network/ { ing = 1; next }
      /^### |^=====/       { ing = 0 }
      ing && name != "" && !got[name] {
        if (match($0, /[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+\//)) {
          ip = substr($0, RSTART, RLENGTH - 1)
          if (ip !~ /^127\./ && ip !~ /^169\.254\./) { print name "=" ip; got[name] = 1 }
        }
      }' "$A01")
    [ "${#HOSTS[@]}" -eq 0 ] || { echo "hosts taken from $A01 (name and first IPv4 of the guest agent; a different address goes into hosts.conf as BASE_HOSTS):"; printf '  %s\n' "${HOSTS[@]}"; }
  fi
fi

if [ "$MODE" = split ]; then
  [ -f "$GEN" ] || die "file not found: $GEN"
  mkdir -p "$DIR"
  # a host section starts at a line "##### <host>" ; it ends at the next such line (another host or the same host, part 2).
  # In every section the lines after the last  echo "### END ...  are dropped (coverage table, notes).
  awk -v dir="$DIR" '
    function flush(   i, last, f) {
      if (host == "") return
      last = 0
      for (i = 1; i <= n; i++) if (buf[i] ~ /^echo "### END /) last = i
      if (last == 0) { warn[host] = warn[host] " section without END line;"; last = n }
      f = dir "/rebaseline-" host ".sh"
      if (!(host in seen)) { printf "" > f; seen[host] = 1; order[++hn] = host }
      for (i = 1; i <= last; i++) print buf[i] >> f
      lines[host] += last; parts[host]++
      n = 0
    }
    /^##### +[A-Za-z0-9][A-Za-z0-9._-]*/ {
      flush()
      h = $0; sub(/^##### +/, "", h); sub(/[^A-Za-z0-9._-].*$/, "", h); host = h; n = 0; next
    }
    /^#+[[:space:]]*$/ { next }
    host != "" { buf[++n] = $0 }
    END {
      flush()
      for (i = 1; i <= hn; i++) { h = order[i]; printf "%-14s %4d lines, %d part(s)%s\n", h, lines[h], parts[h], warn[h] }
      if (hn == 0) { print "NO HOST SECTIONS FOUND (expected lines starting with ##### <host>)"; exit 3 }
    }' "$GEN" || die "split failed"
  echo "written to: $DIR/rebaseline-<host>.sh"
  exit 0
fi

# ---- run ----
[ "${#HOSTS[@]}" -gt 0 ] || die "at least one --host NAME=IP is needed (or BASE_HOSTS in the conf file, or a guest list with IPs in A01: --a01 FILE)"
[ -n "$USERN" ] || die "--user is needed"
[ -n "$KEY" ] || die "--key is needed"
case "$USERN $VIA" in *"<"*) die "user or jump host is still the template in $CONF" ;; esac
[ -f "$KEY" ] || die "key file not found: $KEY"
SSHO=(-o BatchMode=yes -o StrictHostKeyChecking=accept-new -o IdentityAgent=none -o IdentitiesOnly=yes -i "$KEY")
if [ -n "$VIA" ]; then
  [ -n "$VIAKEY" ] || die "--via needs --via-key"; [ -f "$VIAKEY" ] || die "key file not found: $VIAKEY"
  SSHO+=(-o "ProxyCommand=ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o IdentityAgent=none -o IdentitiesOnly=yes -i '$VIAKEY' -W %h:%p '$VIA'")
fi
command -v ssh >/dev/null || die "ssh not found"
FAILED=0; RAN=0
for hp in "${HOSTS[@]}"; do
  name="${hp%%=*}"; ip="${hp#*=}"
  [ "$name" != "$hp" ] && [ -n "$ip" ] || die "--host must look like NAME=IP: $hp"
  if [ -n "$ONLY" ] && ! printf ',%s,' "$ONLY" | grep -q ",$name,"; then continue; fi
  script="$DIR/rebaseline-$name.sh"; out="$DIR/A12_baseline-$name.txt"
  [ -f "$script" ] || script="$SCRIPT"
  [ -f "$script" ] || { echo "SKIP  $name: no script ($script not found)"; FAILED=1; continue; }
  if [ -s "$out" ] && [ "$FORCE" = 0 ]; then echo "SKIP  $name: $out already has content (use --force)"; continue; fi   # an empty placeholder file is no reason to skip
  echo "RUN   $name ($ip) ..."
  tmp="$out.part"
  # the whole script is read first ($(cat)), so a command inside it can never swallow the rest of the script from stdin
  RC='exec 2>&1; bash -c "$(cat)"'
  ssh "${SSHO[@]}" "$USERN@$ip" "$RC" < "$script" > "$tmp" 2> "$tmp.err" || rc=$?
  rc="${rc:-0}"
  if [ "$rc" -ne 0 ] || [ ! -s "$tmp" ]; then
    echo "FAIL  $name: ssh exit $rc, output empty or error (see $tmp.err)"; FAILED=1; unset rc; continue
  fi
  unset rc
  mv "$tmp" "$out"; rm -f "$tmp.err"
  want="$(grep -c '^echo "### END ' "$script" || true)"; got="$(grep -c '^### END ' "$out" || true)"
  if [ "$got" -lt "$want" ]; then echo "WARN  $name: $got of $want END markers in the output, the run may be incomplete: $out"; FAILED=1
  else echo "OK    $name: $(wc -l < "$out" | tr -d ' ') lines, $got/$want END markers -> $out"; fi
  # PROJECT FILES section: each file goes to A03_extra-material/<host>/<path on the host>, A12 keeps only the list
  if grep -q '^----- FILE ' "$out"; then
    X="$DIR/../00_inputs/A03_extra-material"; [ -d "$X" ] || X="$DIR/project-files"
    nf="$(awk -v base="$X/$name" '
      /^----- FILE / { p = substr($0, 12); sub(/ \([0-9]+ lines\)$/, "", p); if (p !~ /^\// || p ~ /\.\./) { p = ""; next }
                       f = base p; d = f; sub(/\/[^\/]*$/, "", d); system("mkdir -p \"" d "\""); printf "" > f; n++; next }
      /^----- END FILE$/ { if (p != "") close(f); p = ""; next }
      p != "" { print >> f }
      END { print n + 0 }' "$out")"
    awk -v rel="A03_extra-material/$name" '
      /^----- FILE / { p = substr($0, 12); sub(/ \([0-9]+ lines\)$/, "", p); print "file: " p " -> " rel p; skip = 1; next }
      /^----- END FILE$/ { skip = 0; next }
      !skip' "$out" > "$out.tmp" && mv "$out.tmp" "$out"
    echo "      $name: $nf project file(s) -> ${X#"$DIR"/}/$name/ (check them with STD-check-secrets.sh)"
  fi
  RAN=$((RAN + 1))
done
echo "RESULT: $([ "$FAILED" = 0 ] && echo OK || echo "CHECK ABOVE") ($RAN host(s) run)"
[ "$FAILED" = 0 ]
