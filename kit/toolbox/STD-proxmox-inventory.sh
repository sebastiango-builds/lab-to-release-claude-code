#!/usr/bin/env bash
# STD-proxmox-inventory.sh  (input for A01_infra-inventory.txt)
# Run ON the Proxmox VE host (as root). READ-ONLY: it only shows information.
# Default = compact: the important facts per VM/container and a short host part.
#
#   ./STD-proxmox-inventory.sh 101 102 103 > A01_infra-inventory.txt
#   ./STD-proxmox-inventory.sh --full 101 102 103 > A01_infra-inventory-full.txt
#
# Safety: no change to any VM, container or host. Guest-agent calls are a fixed read-only list.
# Lines with password/token/key-like names are masked, but a free-text VM description can
# still hold secrets: read the result once before you upload it.
set -uo pipefail
export LC_ALL=C

PVE_ETC="${PVE_ETC:-/etc/pve}"
NET_D="${NET_D:-/etc/network/interfaces.d}"
TMO=30
HOST=1
FULL=0
FAILED=0

usage() {
  cat << USAGE
Usage: ${0##*/} [--full] [--no-host] [--timeout SECONDS] VMID [VMID ...]

  VMID            one or more VM or container IDs on this node
  --full          also print everything else (complete configs, snapshots, volumes, guest
                  firewall, cluster, CPU/disks, DNS, SDN, all agent data). Long output.
  --no-host       skip the host part
  --timeout N     seconds per command (default: $TMO)
  -h              this help

Compact output per guest: type, name, status, OS type, cores, memory, disks (size and storage),
network cards (MAC, bridge, VLAN, firewall flag), autostart, agent, tags, description.
If the guest agent runs: OS, hostname and IP addresses.

Example:  ${0##*/} 101 102 103 > A01_infra-inventory.txt
USAGE
}
die() { echo "ERROR: $*" >&2; exit 2; }

ids=()
while [ $# -gt 0 ]; do
  case "$1" in
    --full) FULL=1; shift ;;
    --no-host) HOST=0; shift ;;
    --timeout) [ $# -ge 2 ] || die "--timeout needs a value"; TMO="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    --) shift; ids+=("$@"); break ;;
    -*) usage >&2; die "unknown option: $1" ;;
    *) ids+=("$1"); shift ;;
  esac
done
[ "${#ids[@]}" -gt 0 ] || { usage >&2; exit 2; }
[[ "$TMO" =~ ^[1-9][0-9]*$ ]] || die "timeout must be a positive number"
for i in "${ids[@]}"; do [[ "$i" =~ ^[0-9]{3,9}$ ]] || die "not a VMID: $i"; done
command -v qm > /dev/null || die "qm not found: run this on a Proxmox VE host"

mask() {
  sed -E '
    s/^([[:space:]]*(cipassword|password|passwd|token|secret|keyring|sshkeys|key|encryption-key)([[:space:]]*[:=]|[[:space:]]+)).*/\1(masked)/I
    s/((password|passwd|secret|token)=)[^,[:space:]]+/\1(masked)/Ig
  '
}

# run TITLE COMMAND...   (set KEEP='regex' before the call to keep only matching lines)
run() {
  local title="$1"; shift
  local out rc
  printf '\n### %s\n$ %s\n' "$title" "$*"
  out="$(timeout "$TMO" "$@" 2>&1)"; rc=$?
  if [ -n "${KEEP:-}" ] && [ "$rc" -eq 0 ]; then out="$(printf '%s\n' "$out" | grep -E "$KEEP" || true)"; fi
  if [ -n "$out" ]; then printf '%s\n' "$out" | mask; fi
  if [ "$rc" -ne 0 ]; then
    FAILED=$((FAILED + 1))
    if [ "$rc" -eq 124 ]; then echo "(timeout after ${TMO}s)"; else echo "(exit code $rc, not available or failed)"; fi
  fi
  return 0
}

show_file() {  # title, path
  if [ -r "$2" ]; then run "$1" cat "$2"; else printf '\n### %s\n$ cat %s\n(not found)\n' "$1" "$2"; fi
}
have() { command -v "$1" > /dev/null 2>&1; }

CONF_KEYS='^(name|hostname|ostype|cores|sockets|vcpus|cpu|memory|balloon|swap|bios|machine|boot|onboot|agent|tags|description|unprivileged|nameserver|searchdomain|rootfs|mp[0-9]+|net[0-9]+|ipconfig[0-9]+|ciuser|cicustom|(scsi|sata|virtio|ide)[0-9]+|efidisk[0-9]+|tpmstate[0-9]+):'

# ------------------------------------------------------------------ host
host_section() {
  printf '\n\n===== PROXMOX HOST %s =====\n' "$(hostname)"
  run "version" pveversion
  run "all virtual machines" qm list
  run "all containers" pct list
  run "storage status" pvesm status
  run "network: addresses" ip -br addr
  run "network: routes" ip route
  show_file "network: interfaces file (bridges, VLANs)" /etc/network/interfaces
  local nf
  for nf in "$NET_D"/*; do [ -f "$nf" ] && show_file "network: $nf (sourced by the interfaces file)" "$nf"; done
  run "network: IP forwarding" sysctl net.ipv4.ip_forward
  have iptables && run "network: NAT rules" iptables -t nat -S
  show_file "backup jobs (no file = no jobs configured)" "$PVE_ETC/jobs.cfg"
  if [ "$FULL" = 1 ]; then
    run "versions (all packages)" pveversion -v
    run "uptime" uptime
    run "time and timezone" timedatectl
    run "failed services" systemctl --failed --no-pager
    run "cluster" pvecm status
    run "cpu" lscpu
    run "memory" free -h
    run "block devices" lsblk
    run "filesystems" df -h
    have zpool && run "zfs pools" zpool status
    have zfs && run "zfs datasets" zfs list
    have vgs && run "lvm volume groups" vgs
    have lvs && run "lvm volumes" lvs
    show_file "storage config" "$PVE_ETC/storage.cfg"
    run "network: links" ip -br link
    run "network: bridge vlans" bridge vlan show
    show_file "dns: resolv.conf" /etc/resolv.conf
    show_file "hosts file" /etc/hosts
    local f
    for f in "$PVE_ETC"/sdn/*.cfg; do [ -e "$f" ] && show_file "sdn: $(basename "$f")" "$f"; done
    run "firewall status" pve-firewall status
    show_file "firewall: cluster" "$PVE_ETC/firewall/cluster.fw"
    show_file "firewall: this host" "$PVE_ETC/local/host.fw"
    show_file "backup jobs (old format)" "$PVE_ETC/vzdump.cron"
    show_file "vzdump defaults" /etc/vzdump.conf
  fi
}

# network of a guest from the guest agent: one line per real interface, no container noise
agent_net() {  # vmid
  local out rc
  printf '\n### guest agent: network (container/virtual interfaces and link-local IPv6 hidden)\n$ qm agent %s network-get-interfaces\n' "$1"
  out="$(timeout "$TMO" qm agent "$1" network-get-interfaces 2>&1)"; rc=$?
  if [ "$rc" -ne 0 ]; then FAILED=$((FAILED + 1)); echo "(exit code $rc, not available or failed)"; return 0; fi
  if have python3; then
    printf '%s\n' "$out" | python3 -c '
import json, re, sys
try:
    data = json.load(sys.stdin)
except Exception:
    print("(could not parse the agent output)")
    sys.exit(0)
if isinstance(data, dict):
    data = data.get("result", [])
hide = re.compile(r"^(lo|docker\d*|br-.*|veth.*|virbr.*|cni.*|flannel.*|cali.*|kube.*|tun\d*|tap.*)$")
hidden = 0
for i in data:
    name = i.get("name", "?")
    if hide.match(name):
        hidden += 1
        continue
    addrs = []
    for a in i.get("ip-addresses", []):
        ip = a.get("ip-address", "")
        if ip.lower().startswith("fe80"):
            continue
        addrs.append("%s/%s" % (ip, a.get("prefix", "?")))
    print("%-12s %-18s %s" % (name, i.get("hardware-address", ""), " ".join(addrs) if addrs else "(no address)"))
if hidden:
    print("(%d container/virtual interface(s) hidden)" % hidden)
'
  else
    printf '%s\n' "$out" | grep -E '"name"|"hardware-address"|"ip-address"|"prefix"' | mask
  fi
  return 0
}

# ------------------------------------------------------------------ guests
storages_of() {
  sed -n -E 's/^(scsi|sata|virtio|ide|efidisk|tpmstate|unused|rootfs|mp)[0-9]*:[[:space:]]*([^:,[:space:]]+):.*/\2/p' | sort -u
}

guest() {
  local id="$1" kind="" conf="" name cfg s cmd
  if [ -f "$PVE_ETC/qemu-server/$id.conf" ]; then kind=vm; conf="$PVE_ETC/qemu-server/$id.conf"
  elif [ -f "$PVE_ETC/lxc/$id.conf" ]; then kind=ct; conf="$PVE_ETC/lxc/$id.conf"; fi

  if [ -z "$kind" ]; then
    printf '\n\n===== GUEST %s: not found on this node =====\n' "$id"
    run "cluster resources (find the node of $id)" pvesh get /cluster/resources --type vm --output-format text
    return 0
  fi

  if [ "$kind" = vm ]; then name="$(sed -n 's/^name: //p' "$conf" | head -n 1)"; else name="$(sed -n 's/^hostname: //p' "$conf" | head -n 1)"; fi
  printf '\n\n===== GUEST %s (%s) name: %s =====\n' "$id" "$kind" "${name:-unknown}"

  if [ "$kind" = vm ]; then
    run "status" qm status "$id"
    KEEP="$CONF_KEYS" run "key config" qm config "$id"
    cfg="$(qm config "$id" 2> /dev/null)"
  else
    run "status" pct status "$id"
    KEEP="$CONF_KEYS" run "key config" pct config "$id"
    cfg="$(pct config "$id" 2> /dev/null)"
  fi

  if [ "$kind" = vm ]; then
    if printf '%s\n' "$cfg" | grep -qE '^agent:[[:space:]]*(1|enabled=1)' && qm status "$id" 2> /dev/null | grep -q 'status: running'; then
      KEEP='"pretty-name"|"kernel-release"' run "guest agent: OS" qm agent "$id" get-osinfo
      KEEP='"host-name"' run "guest agent: hostname" qm agent "$id" get-host-name
      agent_net "$id"
    else
      printf '\n### guest agent\n(not queried: agent not enabled or VM not running; IPs and OS are unknown here, A12 will show them)\n'
    fi
  fi

  if [ "$FULL" = 1 ]; then
    if [ "$kind" = vm ]; then
      run "FULL status" qm status "$id" --verbose
      run "FULL config" qm config "$id"
      run "FULL pending changes" qm pending "$id"
      run "FULL snapshots" qm listsnapshot "$id"
    else
      run "FULL config" pct config "$id"
      run "FULL pending changes" pct pending "$id"
      run "FULL snapshots" pct listsnapshot "$id"
    fi
    while IFS= read -r s; do
      [ -n "$s" ] && run "FULL volumes on storage $s" pvesm list "$s" --vmid "$id"
    done < <(printf '%s\n' "$cfg" | storages_of)
    show_file "FULL firewall: guest $id" "$PVE_ETC/firewall/$id.fw"
    if [ "$kind" = vm ] && printf '%s\n' "$cfg" | grep -qE '^agent:' && qm status "$id" 2> /dev/null | grep -q 'status: running'; then
      for cmd in ping get-timezone get-time get-fsinfo get-vcpus; do run "FULL guest agent: $cmd" qm agent "$id" "$cmd"; done
    fi
  fi
}

# ------------------------------------------------------------------ main
echo "# A01 INFRA INVENTORY ($([ "$FULL" = 1 ] && echo full || echo compact)), created by STD-proxmox-inventory.sh"
echo "date:  $(date '+%F %T %Z')"
echo "node:  $(hostname)"
echo "vmids: ${ids[*]}"
echo "note:  read-only; password/token/key-like lines are masked"
[ "$HOST" = 0 ] || host_section
for id in "${ids[@]}"; do guest "$id"; done
printf '\n\n===== END: %s command(s) failed or not available =====\n' "$FAILED"
