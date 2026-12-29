#!/usr/bin/env bash
# STD-rebaseline-facts.sh  (ST-05, CTX-A)  -- the fixed, read-only rebaseline of one Linux host.
# Prints the CURRENT facts of the host: identity, OS, network, ports, services, containers, versions.
# It only reads and prints: no file is written, nothing is changed, nothing is installed or restarted.
# No secrets: no config file contents, no password hashes, no keys, no tokens, no crontab contents.
# Commands that need root use "sudo -n"; without passwordless sudo they run as the login user (ss without process names,
# docker only for members of the group docker) after a short note. They never wait for a password.
#   On the host by hand:   bash STD-rebaseline-facts.sh      (save the whole output as A12_baseline-<host>.txt)
#   Over SSH for all hosts: STD-run-rebaseline.sh run        (uses this file when no rebaseline-<host>.sh exists)
# Every section starts with a line "### <NAME>"; the last line is "### END facts" (STD-run-rebaseline.sh checks it).
set -u
export LC_ALL=C SYSTEMD_PAGER='' PAGER=cat
c() { echo "\$ $*"; "$@" 2>&1 || true; }
has() { command -v "$1" > /dev/null 2>&1; }
asroot() { if [ "$(id -u)" = 0 ]; then "$@" 2>&1 || true; elif sudo -n true 2>/dev/null; then sudo -n "$@" 2>&1 || true; else echo "(no passwordless sudo: run as $(id -un), output may be incomplete)"; "$@" 2>&1 || true; fi; }

echo "### IDENTITY"
c hostname
c hostname -f
grep -E '^(PRETTY_NAME|ID|VERSION_ID)=' /etc/os-release 2>/dev/null || true
c uname -r
c date -R
has timedatectl && c timedatectl show -p Timezone -p NTPSynchronized
c uptime
c id -un

echo "### HARDWARE"
c nproc
c free -h
has lsblk && c lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT
c df -hT -x tmpfs -x devtmpfs -x overlay

echo "### NETWORK"
c ip -br addr
c ip -br link
c ip route
c ip -6 route
if has resolvectl; then resolvectl dns 2>/dev/null || true; resolvectl domain 2>/dev/null || true; fi
grep -E '^(nameserver|search|domain)' /etc/resolv.conf 2>/dev/null || true
echo "\$ ss -tulpn"; asroot ss -tulpn

echo "### FIREWALL"
if has nft; then echo "\$ nft list ruleset"; asroot nft list ruleset; fi
if has firewall-cmd; then echo "\$ firewall-cmd --list-all"; asroot firewall-cmd --list-all; fi
if has ufw; then echo "\$ ufw status verbose"; asroot ufw status verbose; fi

echo "### ACCOUNTS"
echo "local users (uid 1000 and up, names only):"
awk -F: '$3 >= 1000 && $3 < 65534 { print "  " $1 }' /etc/passwd
for g in sudo wheel docker; do getent group "$g" 2>/dev/null | awk -F: '{ print "group " $1 ": " $4 }'; done

echo "### SERVICES"
if has systemctl; then
  c systemctl list-units --type=service --state=running --no-pager --no-legend
  c systemctl list-unit-files --type=service --state=enabled --no-pager --no-legend
  c systemctl list-timers --no-pager --no-legend
  c systemctl --failed --no-pager --no-legend
fi
echo "cron files (names only):"; ls -l /etc/cron.d 2>/dev/null || true

echo "### CONTAINERS"
if has docker; then echo "\$ docker ps -a"; asroot docker ps -a --format '{{.Names}}  {{.Image}}  {{.Status}}  {{.Ports}}'; fi
if has podman; then echo "\$ podman ps -a"; podman ps -a --format '{{.Names}}  {{.Image}}  {{.Status}}  {{.Ports}}' 2>&1 || true; fi
if has docker && docker compose version > /dev/null 2>&1; then echo "\$ docker compose ls"; asroot docker compose ls; fi

echo "### VERSIONS"
for t in nginx haproxy keepalived caddy apache2 httpd docker podman containerd kubectl k3s ansible terraform git python3 node java postgres psql mysql mariadb redis-server; do
  has "$t" || continue
  case "$t" in
    nginx|haproxy|apache2|httpd) v="$("$t" -v 2>&1 | head -n1)" ;;
    java) v="$(java -version 2>&1 | head -n1)" ;;
    kubectl) v="$(kubectl version --client 2>&1 | head -n1)" ;;
    *) v="$("$t" --version 2>&1 | head -n1)" ;;
  esac
  echo "$t: $v"
done
if has dpkg-query; then echo "packages installed: $(dpkg-query -f '.\n' -W 2>/dev/null | wc -l)"; fi
if has rpm; then echo "packages installed: $(rpm -qa 2>/dev/null | wc -l)"; fi

echo "### PROJECT FILES"
# the config files of every Compose project (they are often typed in an editor and are not in any log): text files up to 64 KB,
# at most 4 levels below the folder of the compose file, never .env*, keys, logs or data folders. STD-run-rebaseline.sh moves them to A03.
if has docker && docker compose version > /dev/null 2>&1; then
  n=0
  for cf in $(asroot docker compose ls -a --format json 2>/dev/null | grep -o '"ConfigFiles":"[^"]*"' | sed 's/^"ConfigFiles":"//; s/"$//' | tr ',' '\n' | sort -u); do
    d="$(dirname "$cf")"; [ -d "$d" ] || continue
    while IFS= read -r f; do
      [ "$n" -lt 60 ] || { echo "(more files not shown: limit 60)"; break; }
      grep -qI '' "$f" 2>/dev/null || continue
      echo "----- FILE $f ($(wc -l < "$f" | tr -d ' ') lines)"; cat "$f"; [ -z "$(tail -c 1 "$f")" ] || echo
      echo "----- END FILE"; n=$((n + 1))
    done < <(find "$d" -maxdepth 4 \( -name .git -o -name data -o -name node_modules -o -name '*-data' \) -prune -o -type f -size -65k \
               ! -name '.env*' ! -name '*.key' ! -name '*.pem' ! -name 'id_*' ! -name '*.log' ! -iname '*secret*' ! -iname '*password*' -print 2>/dev/null | sort)
  done
fi

echo "### END facts"
