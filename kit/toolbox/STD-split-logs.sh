#!/usr/bin/env bash
# STD-split-logs.sh  (workflow ST-01)
# Splits big run 2 logs into parts at line boundaries and writes an index.
# Input files are only read, never changed.
#
# Expected log name: A00_run2_<host>_<NN>_<topic>.log
# Part name:         A00_run2_<host>_<NN>_<topic>_part<PP>.log
# Index (Markdown):  file | host | topic | part | lines
set -euo pipefail

LINES=1000
PARTS_DIR="./parts"
INDEX="./S02_logs-index.md"
FORCE=0

usage() {
  cat << USAGE
Usage: ${0##*/} [-n LINES] [-o PARTS_DIR] [-i INDEX_FILE] [--force] <log-file-or-folder>...

  -n LINES      max lines per part (default: $LINES)
  -o PARTS_DIR  where the parts are written (default: $PARTS_DIR)
  -i INDEX_FILE index file to write (default: $INDEX)
  --force       overwrite existing parts and index
  -h            this help

Folders are searched recursively for A00_run2_*.log.
Typical call from CTX-A_planning/01_split-logs/:
  ${0##*/} ../00_inputs/A00_run2-logs
USAGE
}

die() { echo "ERROR: $*" >&2; exit 1; }

inputs=()
while [ $# -gt 0 ]; do
  case "$1" in
    -n) [ $# -ge 2 ] || die "-n needs a value"; LINES="$2"; shift 2 ;;
    -o) [ $# -ge 2 ] || die "-o needs a value"; PARTS_DIR="$2"; shift 2 ;;
    -i) [ $# -ge 2 ] || die "-i needs a value"; INDEX="$2"; shift 2 ;;
    --force) FORCE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) usage >&2; die "unknown option: $1" ;;
    *) inputs+=("$1"); shift ;;
  esac
done

[ "${#inputs[@]}" -gt 0 ] || { usage >&2; die "no input given"; }
[[ "$LINES" =~ ^[1-9][0-9]*$ ]] || die "LINES must be a positive number"
split --version 2>/dev/null | grep -q GNU || die "GNU split is required (Linux or WSL)"

# collect log files
files=()
for in in "${inputs[@]}"; do
  if [ -d "$in" ]; then
    while IFS= read -r -d '' f; do files+=("$f"); done \
      < <(find "$in" -type f -name 'A00_run2_*.log' ! -name '*_part[0-9][0-9]*.log' -print0 | sort -z)
  elif [ -f "$in" ]; then
    files+=("$in")
  else
    die "not found: $in"
  fi
done
[ "${#files[@]}" -gt 0 ] || die "no A00_run2_*.log files found"

if [ "$FORCE" = 0 ] && [ -s "$INDEX" ]; then die "index exists: $INDEX (use --force)"; fi
mkdir -p "$PARTS_DIR"

tmp_rows="$(mktemp)"
trap 'rm -f "$tmp_rows"' EXIT
total_parts=0
warn=0

for f in "${files[@]}"; do
  base="$(basename "$f")"
  stem="${base%.log}"
  host="unknown"; topic="unknown"
  if [[ "$stem" =~ ^A00_run2_([^_]+)_([0-9]+)_(.+)$ ]]; then
    host="${BASH_REMATCH[1]}"; topic="${BASH_REMATCH[3]}"
  else
    echo "WARN: name does not match A00_run2_<host>_<NN>_<topic>.log: $base" >&2
    warn=$((warn+1))
  fi

  if [ "$FORCE" = 0 ] && compgen -G "$PARTS_DIR/${stem}_part*.log" > /dev/null; then
    die "parts for $base already exist in $PARTS_DIR (use --force)"
  fi
  rm -f "$PARTS_DIR/${stem}"_part*.log

  split -l "$LINES" -d -a 2 --additional-suffix=.log "$f" "$PARTS_DIR/${stem}_part"
  # split numbers from 00, we want 01
  mapfile -t made < <(find "$PARTS_DIR" -maxdepth 1 -name "${stem}_part[0-9][0-9].log" | sort -r)
  for p in "${made[@]}"; do
    n="${p##*_part}"; n="${n%.log}"
    new="$(printf '%02d' $((10#$n + 1)))"
    mv "$p" "$PARTS_DIR/${stem}_part${new}.log"
  done

  mapfile -t parts < <(find "$PARTS_DIR" -maxdepth 1 -name "${stem}_part[0-9][0-9].log" | sort)
  count="${#parts[@]}"
  if [ "$count" -eq 0 ]; then
    echo "WARN: empty file, no parts: $base" >&2
    printf '| %s | %s | %s | 0/0 | 0 |\n' "$base" "$host" "$topic" >> "$tmp_rows"
    warn=$((warn+1))
    continue
  fi
  i=0
  for p in "${parts[@]}"; do
    i=$((i+1))
    lines="$(wc -l < "$p" | tr -d ' ')"
    printf '| %s | %s | %s | %d/%d | %s |\n' "$(basename "$p")" "$host" "$topic" "$i" "$count" "$lines" >> "$tmp_rows"
  done
  total_parts=$((total_parts+count))
done

{
  echo "# S02 logs index"
  echo
  echo "Created: $(date +%F), lines per part: $LINES, source files: ${#files[@]}, parts: $total_parts"
  echo
  echo "| file | host | topic | part | lines |"
  echo "|---|---|---|---|---|"
  cat "$tmp_rows"
} > "$INDEX"

echo "Done: ${#files[@]} log file(s) -> $total_parts part(s) in $PARTS_DIR"
echo "Index: $INDEX"
[ "$warn" -eq 0 ] || echo "Warnings: $warn (see above)"
