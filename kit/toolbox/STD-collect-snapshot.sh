#!/usr/bin/env bash
# STD-collect-snapshot.sh  (workflow ST-08, ST-13, PR-12 recheck)
# Collects all files of a local folder into ONE text file (numbered lines),
# with sha256 per file, a size report, and an automatic split by folder when
# the text gets too long for one upload. The folder is only read.
#
# Used for: A16_prestructure-snapshot.txt, B12x_snapshot-current.txt,
#           B14_prestructure-snapshot-final.txt
# Split names: A16_x.txt -> A16a_x.txt, A16b_x.txt, ...   (every part has the full index)
#
# Safety: files that look like secrets or logs (*.log, .env*, *.pem, *.key, id_rsa*,
# *.pfx, *.tfstate, ...) are listed with sha256 but their CONTENT IS WITHHELD.
# Binary files are listed only. Run on the local machine, never in a shared place.
set -euo pipefail
export LC_ALL=C

MAXLINES=8000
OUT=""
FORCE=0

usage() {
  cat << USAGE
Usage: ${0##*/} <folder> -o OUTPUT_FILE [-m MAX_LINES] [--force]

  -o FILE      output file (required); with a split, letters a, b, c ... are inserted
  -m N         max lines per output file (default: $MAXLINES)
  --force      overwrite existing output files
  -h           this help

Example from CTX-A_planning/11_snapshot-pre/:
  ${0##*/} ../../PRE -o A16_prestructure-snapshot.txt
USAGE
}

die() { echo "ERROR: $*" >&2; exit 1; }
warn() { echo "WARNING: $*" >&2; }

[ $# -ge 1 ] || { usage >&2; exit 1; }
case "$1" in -h|--help) usage; exit 0 ;; esac
DIR="$1"; shift
while [ $# -gt 0 ]; do
  case "$1" in
    -o) [ $# -ge 2 ] || die "-o needs a value"; OUT="$2"; shift 2 ;;
    -m) [ $# -ge 2 ] || die "-m needs a value"; MAXLINES="$2"; shift 2 ;;
    --force) FORCE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; die "unknown option: $1" ;;
  esac
done

[ -d "$DIR" ] || die "not a folder: $DIR"
[ -n "$OUT" ] || { usage >&2; die "-o is required"; }
[[ "$MAXLINES" =~ ^[1-9][0-9]*$ ]] || die "MAX_LINES must be a positive number"
if command -v sha256sum > /dev/null; then sha() { sha256sum "$1" | cut -d' ' -f1; }
elif command -v shasum > /dev/null; then sha() { shasum -a 256 "$1" | cut -d' ' -f1; }
else die "sha256sum or shasum not found"; fi

NAME="$(basename "$(cd "$DIR" && pwd)")"
OUT_ABS="$(cd "$(dirname "$OUT")" 2> /dev/null && pwd)/$(basename "$OUT")" || die "output folder does not exist: $(dirname "$OUT")"

forbidden() {
  case "${1##*/}" in
    *.example|*.example.*|*.sample) return 1 ;;   # templates with placeholders (same rule as STD-check-files.sh)
    *.log|.env|.env.*|*.pem|*.key|id_rsa*|id_ed25519*|*.pfx|*.p12|*.tfstate|*.tfstate.backup|*.kdbx) return 0 ;;
    *) return 1 ;;
  esac
}

# ---------- collect file facts ----------
mapfile -d '' -t PATHS < <(cd "$DIR" && find . -path ./.git -prune -o -type f -print0 | sed -z 's#^\./##' | sort -z)
P=(); BY=(); LN=(); SHA=(); ST=(); COST=(); GRP=()
total_lines=0; total_bytes=0
withheld=(); binaries=()
for p in "${PATHS[@]}"; do
  f="$DIR/$p"
  if [ "$(cd "$(dirname "$f")" && pwd)/$(basename "$f")" = "$OUT_ABS" ]; then continue; fi
  by="$(wc -c < "$f" | tr -d ' ')"
  ln="$(awk 'END{print NR}' "$f")"
  if [ "$by" -eq 0 ]; then st=empty; ln=0
  elif forbidden "$p"; then st=withheld; withheld+=("$p")
  elif ! grep -qI '' "$f"; then st=binary; ln=0; binaries+=("$p")
  else st=text; fi
  if [ "$st" = text ]; then cost=$((ln + 2)); else cost=3; fi
  P+=("$p"); BY+=("$by"); LN+=("$ln"); SHA+=("$(sha "$f")"); ST+=("$st"); COST+=("$cost")
  if [[ "$p" == */* ]]; then GRP+=("${p%%/*}"); else GRP+=("(root)"); fi
  [ "$st" != text ] || total_lines=$((total_lines + ln))
  total_bytes=$((total_bytes + by))
done
N="${#P[@]}"
[ "$N" -gt 0 ] || die "no files found in $DIR"

# ---------- order by group, then path ----------
mapfile -t ORD < <(for i in "${!P[@]}"; do printf '%s\t%s\t%d\n' "${GRP[$i]}" "${P[$i]}" "$i"; done | sort -t$'\t' -k1,1 -k2,2 | cut -f3)

# ---------- assign parts (split by folder) ----------
BUDGET=$((MAXLINES - N - 14))
[ "$BUDGET" -gt 20 ] || die "MAX_LINES too small for $N files (index needs about $((N + 14)) lines), use a larger -m"
PART=(); cur=1; used=0; i=0; toolong=()
while [ "$i" -lt "$N" ]; do
  g="${GRP[${ORD[$i]}]}"; j=$i; gtotal=0
  while [ "$j" -lt "$N" ] && [ "${GRP[${ORD[$j]}]}" = "$g" ]; do gtotal=$((gtotal + COST[${ORD[$j]}])); j=$((j+1)); done
  if [ $((used + gtotal)) -le "$BUDGET" ]; then
    for ((k=i; k<j; k++)); do PART[${ORD[$k]}]=$cur; done; used=$((used + gtotal))
  elif [ "$gtotal" -le "$BUDGET" ]; then
    cur=$((cur+1)); used=$gtotal
    for ((k=i; k<j; k++)); do PART[${ORD[$k]}]=$cur; done
  else
    if [ "$used" -gt 0 ]; then cur=$((cur+1)); used=0; fi
    for ((k=i; k<j; k++)); do
      c="${COST[${ORD[$k]}]}"
      if [ $((used + c)) -gt "$BUDGET" ] && [ "$used" -gt 0 ]; then cur=$((cur+1)); used=0; fi
      PART[${ORD[$k]}]=$cur; used=$((used + c))
      [ "$c" -le "$BUDGET" ] || toolong+=("${P[${ORD[$k]}]}")
    done
  fi
  i=$j
done
PARTS=$cur

# ---------- output names ----------
part_name() {  # $1 = part number
  local dir base stem ext id rest letter
  [ "$PARTS" -gt 1 ] || { echo "$OUT"; return; }
  letter="$(printf "\\$(printf '%03o' $((96 + $1)))")"
  dir="$(dirname "$OUT")"; base="$(basename "$OUT")"
  if [[ "$base" =~ ^([A-Za-z]+[0-9]+)(_.*)$ ]]; then
    id="${BASH_REMATCH[1]}"; rest="${BASH_REMATCH[2]}"; echo "$dir/${id}${letter}${rest}"
  else
    stem="${base%.*}"; ext="${base##*.}"; [ "$stem" != "$base" ] || ext=""
    echo "$dir/${stem}${letter}${ext:+.$ext}"
  fi
}
[ "$PARTS" -le 26 ] || die "more than 26 parts, use a larger -m"
for ((k=1; k<=PARTS; k++)); do
  pn="$(part_name "$k")"
  if [ -s "$pn" ] && [ "$FORCE" = 0 ]; then die "output exists: $pn (use --force)"; fi
done

# ---------- write ----------
write_part() {
  local k="$1" pn p
  pn="$(part_name "$k")"
  {
    echo "# SNAPSHOT of $NAME, created by STD-collect-snapshot.sh"
    echo "date:        $(date +%F)"
    [ "$PARTS" -eq 1 ] || echo "part:        $k of $PARTS (every part has the full index, content is split by folder)"
    echo "files:       $N"
    echo "lines:       $total_lines (text content, all parts)"
    echo "bytes:       $total_bytes"
    echo "max lines:   $MAXLINES per file"
    [ "${#withheld[@]}" -eq 0 ] || echo "WITHHELD:    ${#withheld[@]} file(s) with secret/log-like names, content not included"
    [ "${#binaries[@]}" -eq 0 ] || echo "BINARY:      ${#binaries[@]} file(s), content not included"
    echo
    echo "## INDEX (all files)"
    echo "path | bytes | lines | sha256 | status | part"
    for p in "${ORD[@]}"; do
      printf '%s | %s | %s | %s | %s | %s\n' "${P[$p]}" "${BY[$p]}" "${LN[$p]}" "${SHA[$p]}" "${ST[$p]}" "${PART[$p]}"
    done
    echo
    echo "## CONTENT (part $k)"
    for p in "${ORD[@]}"; do
      [ "${PART[$p]}" = "$k" ] || continue
      echo "===== FILE: ${P[$p]} | sha256: ${SHA[$p]} | bytes: ${BY[$p]} | lines: ${LN[$p]} ====="
      case "${ST[$p]}" in
        text)     awk '{ printf "%5d| %s\n", NR, $0 }' "$DIR/${P[$p]}" ;;
        empty)    echo "[empty file]" ;;
        binary)   echo "[binary file, content not included]" ;;
        withheld) echo "[content withheld: forbidden file name pattern]" ;;
      esac
      echo "===== END FILE: ${P[$p]} ====="
    done
  } > "$pn"
  echo "Written: $pn ($(wc -l < "$pn" | tr -d ' ') lines)"
}
for ((k=1; k<=PARTS; k++)); do write_part "$k"; done

# stale files from an earlier run with a different layout (single file vs. split)
if [ "$PARTS" -gt 1 ] && [ -s "$OUT" ]; then warn "old single file still exists, delete it so it is not uploaded by mistake: $OUT"; fi
if [ "$PARTS" -eq 1 ] && [ -s "$(PARTS=2 part_name 1)" ]; then warn "old split part files still exist, delete them: $(PARTS=2 part_name 1) ..."; fi

# ---------- size report ----------
echo
echo "SIZE REPORT: $N files, $total_lines text lines, $total_bytes bytes (about $((total_bytes / 4)) tokens), $PARTS output file(s)"
echo "Largest files by lines:"
for i in "${!P[@]}"; do printf '%s\t%s\n' "${LN[$i]}" "${P[$i]}"; done | sort -rn | head -n 5 | awk -F'\t' '{ printf "  %6d  %s\n", $1, $2 }'
[ "${#withheld[@]}" -eq 0 ] || { warn "content withheld for: ${withheld[*]}"; warn "these files should not be in PRE/ at all, remove them (STD-check-files.sh will flag them)"; }
[ "${#binaries[@]}" -eq 0 ] || warn "binary files listed only: ${binaries[*]}"
[ "${#toolong[@]}" -eq 0 ] || warn "single file(s) longer than one part, they got their own file: ${toolong[*]}"
