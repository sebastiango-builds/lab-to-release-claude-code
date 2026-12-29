#!/usr/bin/env bash
# STD-tree-listing.sh  (workflow ST-08)
# Writes a listing of a folder: tree view, flat file list with sizes, counts.
# Used for A15_prestructure-listing.txt. The folder is only read.
#   ## TREE   tree -a view (without .git)
#   ## FILES  one line per file: path | bytes   (0 bytes = empty file)
set -euo pipefail
export LC_ALL=C

OUT=""
FORCE=0

usage() {
  cat << USAGE
Usage: ${0##*/} <folder> [-o OUTPUT_FILE] [--force]

  -o FILE   write the listing to this file (default: screen)
  --force   overwrite an existing output file
  -h        this help

Example from CTX-A_planning/11_snapshot-pre/:
  ${0##*/} ../../PRE -o A15_prestructure-listing.txt
USAGE
}

die() { echo "ERROR: $*" >&2; exit 1; }

[ $# -ge 1 ] || { usage >&2; exit 1; }
case "$1" in -h|--help) usage; exit 0 ;; esac
DIR="$1"; shift
while [ $# -gt 0 ]; do
  case "$1" in
    -o) [ $# -ge 2 ] || die "-o needs a value"; OUT="$2"; shift 2 ;;
    --force) FORCE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; die "unknown option: $1" ;;
  esac
done

[ -d "$DIR" ] || die "not a folder: $DIR"
if [ -n "$OUT" ] && [ -s "$OUT" ] && [ "$FORCE" = 0 ]; then die "output exists: $OUT (use --force)"; fi

NAME="$(basename "$(cd "$DIR" && pwd)")"

list_files() { (cd "$DIR" && find . -path ./.git -prune -o -type f -print | sed 's#^\./##' | sort); }

tree_view() {
  if command -v tree > /dev/null; then
    (cd "$DIR" && tree -a -I '.git' --noreport .)
  else
    echo "$NAME"
    (cd "$DIR" && find . -path ./.git -prune -o -mindepth 1 -print | sed 's#^\./##' | sort) |
      awk -F/ '{ ind=""; for (i=1;i<NF;i++) ind=ind "    "; print ind "|-- " $NF }'
  fi
}

run() {
  local files dirs empty links
  files="$(list_files | wc -l | tr -d ' ')"
  dirs="$(cd "$DIR" && find . -path ./.git -prune -o -mindepth 1 -type d -print | wc -l | tr -d ' ')"
  empty="$(cd "$DIR" && find . -path ./.git -prune -o -type f -empty -print | wc -l | tr -d ' ')"
  links="$(cd "$DIR" && find . -path ./.git -prune -o -type l -print | wc -l | tr -d ' ')"

  echo "# LISTING of $NAME, created by STD-tree-listing.sh"
  echo "date:    $(date +%F)"
  echo "folders: $dirs"
  echo "files:   $files"
  echo "empty:   $empty"
  if [ "$links" -gt 0 ]; then echo "WARNING: $links symlink(s) found, they are not followed"; fi
  echo
  echo "## TREE"
  tree_view
  echo
  echo "## FILES"
  while IFS= read -r f; do
    printf '%s | %s\n' "$f" "$(wc -c < "$DIR/$f" | tr -d ' ')"
  done < <(list_files)
}

if [ -n "$OUT" ]; then
  run > "$OUT"
  echo "Written: $OUT"
else
  run
fi
