#!/usr/bin/env bash
# STD-repo-info.sh  (workflow ST-02, ST-10 and CTX-C start)
# Prints a read-only info pack about an existing git repo, for upload to the AI.
#   start   = GIT-INFO-PACK 1 -> S03_repo-info-start.txt
#   writing = GIT-INFO-PACK 2 -> B06_repo-info-writing.txt (and C00_repo-info-writing.txt)
# Nothing in the repo is changed. Credentials inside remote URLs are masked.
set -euo pipefail

MAXLINES=300
REPO="."
OUT=""

usage() {
  cat << USAGE
Usage: ${0##*/} <start|writing> [-C REPO_DIR] [-o OUTPUT_FILE] [-l MAX_LINES]

  start     repo tree, README, .gitignore, docs layout, last 10 commits, tags, branches
  writing   README, every .md file under docs/, changelog, last 30 commits,
            open branches, pull requests (needs gh), tags
  -C DIR    repo folder (default: current folder)
  -o FILE   write to this file instead of the screen
  -l N      max lines printed per file (default: $MAXLINES, longer files are cut with a note)
  -h        this help
USAGE
}

die() { echo "ERROR: $*" >&2; exit 1; }

[ $# -ge 1 ] || { usage >&2; exit 1; }
case "$1" in -h|--help) usage; exit 0 ;; esac
MODE="$1"; shift
[ "$MODE" = start ] || [ "$MODE" = writing ] || { usage >&2; die "mode must be start or writing"; }

while [ $# -gt 0 ]; do
  case "$1" in
    -C) [ $# -ge 2 ] || die "-C needs a value"; REPO="$2"; shift 2 ;;
    -o) [ $# -ge 2 ] || die "-o needs a value"; OUT="$2"; shift 2 ;;
    -l) [ $# -ge 2 ] || die "-l needs a value"; MAXLINES="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; die "unknown option: $1" ;;
  esac
done

[[ "$MAXLINES" =~ ^[1-9][0-9]*$ ]] || die "MAX_LINES must be a positive number"
command -v git > /dev/null || die "git not found"
git -C "$REPO" rev-parse --is-inside-work-tree > /dev/null 2>&1 || die "not a git repo: $REPO"
ROOT="$(git -C "$REPO" rev-parse --show-toplevel)"
if [ -n "$OUT" ] && [ -s "$OUT" ]; then die "output exists: $OUT (remove it first)"; fi

g() { git -C "$ROOT" "$@"; }
mask() { sed -E 's#(://)[^/@[:space:]]+@#\1***@#g'; }
section() { printf '\n===== %s =====\n' "$1"; }

print_file() {
  local rel="$1" total
  section "FILE: $rel"
  if [ -f "$ROOT/$rel" ]; then
    total="$(wc -l < "$ROOT/$rel" | tr -d ' ')"
    head -n "$MAXLINES" "$ROOT/$rel"
    [ "$total" -gt "$MAXLINES" ] || [ -z "$(tail -c1 "$ROOT/$rel")" ] || echo   # file without final newline: do not glue the next output to its last line
    [ "$total" -le "$MAXLINES" ] || echo "[... cut: $total lines in file, $MAXLINES shown]"
  else
    echo "(not found)"
  fi
}

default_branch() {
  local b
  b="$(g symbolic-ref --quiet --short refs/remotes/origin/HEAD 2> /dev/null || true)"
  if [ -n "$b" ]; then echo "${b#origin/}"; return; fi
  # no origin/HEAD (for example an empty repo before the first push): the default branch is always main
  echo "main"
}

meta() {
  section "META"
  echo "mode:           $MODE"
  echo "date:           $(date +%F)"
  echo "repo folder:    $(basename "$ROOT")"
  echo "current branch: $(g branch --show-current 2> /dev/null || echo unknown)"
  [ -n "$(g config --get remote.origin.fetch 2> /dev/null)" ] || echo "WARNING:        origin has no fetch refspec (clone of a private repo without login?): git -C <repo> config remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*' && git -C <repo> fetch --tags origin"
  echo "default branch: $(default_branch)$(g rev-parse --verify --quiet HEAD > /dev/null 2>&1 || echo '  (empty repo: the first push creates it)')"
  echo "HEAD:           $(g rev-parse --short HEAD 2> /dev/null || echo 'no commits')"
  if [ -z "$(g status --porcelain)" ]; then echo "working tree:   clean"; else echo "working tree:   NOT clean ($(g status --porcelain | wc -l | tr -d ' ') changed paths)"; fi
  echo "remotes:"
  g remote -v | mask | sed 's/^/  /' || true
}

tree_listing() {
  section "REPO TREE (without .git)"
  if command -v tree > /dev/null; then
    (cd "$ROOT" && tree -a -I '.git' --noreport)
  else
    (cd "$ROOT" && find . -path ./.git -prune -o -print | sort | sed 's#^\./##')
  fi
}

docs_layout() {
  section "DOCS LAYOUT"
  if [ -d "$ROOT/docs" ]; then
    (cd "$ROOT" && find docs -print | sort)
  else
    echo "(no docs folder)"
  fi
}

commits() {
  section "LAST $1 COMMITS"
  g log -n "$1" --format='%h %ad %s' --date=short 2> /dev/null || echo "(no commits)"
}

tags() {
  section "TAGS (newest first)"
  local t
  t="$(g for-each-ref --sort=-creatordate --format='%(refname:short) %(creatordate:short) %(subject)' refs/tags | head -n 20)"
  if [ -n "$t" ]; then echo "$t"; else echo "(no tags)"; fi
}

branches() {
  section "BRANCHES"
  g branch -a -vv --no-color 2> /dev/null | cut -c1-160 | mask || echo "(none)"
}

open_branches() {
  local d; d="$(default_branch)"
  section "OPEN BRANCHES (remote, not merged into $d)"
  if [ "$d" != unknown ] && g show-ref --verify --quiet "refs/remotes/origin/$d"; then
    local r
    r="$(g branch -r --no-merged "origin/$d" --no-color 2> /dev/null | grep -v 'origin/HEAD' || true)"
    if [ -n "$r" ]; then echo "$r"; else echo "(none)"; fi
  else
    echo "(cannot tell: no origin/$d, run git fetch first)"
  fi
}

pull_requests() {
  section "OPEN PULL REQUESTS"
  if command -v gh > /dev/null && (cd "$ROOT" && gh auth status > /dev/null 2>&1); then
    (cd "$ROOT" && gh pr list --state open --limit 20 2> /dev/null) || echo "(gh could not list PRs)"
  else
    echo "(not available: gh missing or not logged in, check the PR list by hand)"
  fi
}

run() {
  echo "# GIT-INFO-PACK ($MODE), created by STD-repo-info.sh"
  meta
  if [ "$MODE" = start ]; then
    tree_listing
    print_file README.md
    print_file .gitignore
    docs_layout
    commits 10
    tags
    branches
  else
    print_file README.md
    # every Markdown file under docs/ (so that PR-11 sees what it replaces), then the changelog
    if [ -d "$ROOT/docs" ]; then
      while IFS= read -r f; do print_file "$f"; done < <(cd "$ROOT" && find docs -type f -name '*.md' | sort)
    fi
    print_file CHANGELOG.md
    commits 30
    open_branches
    pull_requests
    tags
  fi
}

if [ -n "$OUT" ]; then
  run > "$OUT"
  echo "Written: $OUT ($(wc -l < "$OUT" | tr -d ' ') lines)"
else
  run
fi
