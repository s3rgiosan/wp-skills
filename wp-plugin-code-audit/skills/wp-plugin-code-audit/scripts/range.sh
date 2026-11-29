#!/usr/bin/env bash
# Works out which commits a diff-scoped plugin audit covers, then prints a
# summary for the user to approve before any auditing starts.
#
# Usage: bash range.sh <plugin-dir> <out-dir> --base <ref> [--head <ref>]
#
#   --base <ref>       Base is this ref, for example the last release tag.
#   --head <ref>       Head is this ref. The default is HEAD.
#
# Writes <out-dir>/scope.json (refs, SHAs, counts, warnings) and
# <out-dir>/changed.json (path, status and new-side line ranges for every
# changed file).
# Exit status: 0 = range resolved, 2 = usage error or refused.
# Only reads the repository: nothing is fetched, checked out, stashed or
# written inside it.

set -euo pipefail

usage() {
  sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//' >&2
  exit 2
}

die() {
  echo "ERROR: $*" >&2
  exit 2
}

PLUGIN_DIR=""
OUT_DIR=""
BASE_REF=""
HEAD_REF="HEAD"

[ "$#" -ge 1 ] || usage
case "$1" in -h|--help) usage ;; esac
[ "$#" -ge 2 ] || usage
PLUGIN_DIR="$1"
OUT_DIR="$2"
shift 2

while [ "$#" -gt 0 ]; do
  case "$1" in
    --base) [ "$#" -ge 2 ] || die "--base needs a ref"; BASE_REF="$2"; shift 2 ;;
    --head) [ "$#" -ge 2 ] || die "--head needs a ref"; HEAD_REF="$2"; shift 2 ;;
    -h|--help) usage ;;
    *) die "unknown argument: $1" ;;
  esac
done

[ -n "$BASE_REF" ] || die "give --base <ref>"

command -v git >/dev/null 2>&1 || die "git is required"
[ -d "$PLUGIN_DIR" ] || die "plugin directory not found: $PLUGIN_DIR"
PLUGIN_ABS="$(cd "$PLUGIN_DIR" && pwd -P)"

git_in() { git -C "$PLUGIN_ABS" "$@"; }

if [ "$(git_in rev-parse --is-inside-work-tree 2>/dev/null || true)" != "true" ]; then
  die "not a git work tree: $PLUGIN_DIR"
fi
REPO_ROOT="$(cd "$(git_in rev-parse --show-toplevel)" && pwd -P)"
PREFIX="$(git_in rev-parse --show-prefix)"

# Resolve the out-dir to a physical path before it exists, so that the
# check also catches a path that goes through a symlink.
abs_path() {
  local p="$1" rest=""
  case "$p" in /*) ;; *) p="$PWD/$p" ;; esac
  while [ ! -d "$p" ]; do
    rest="/$(basename "$p")$rest"
    p="$(dirname "$p")"
  done
  printf '%s%s\n' "$(cd "$p" && pwd -P)" "$rest"
}

OUT_ABS="$(abs_path "$OUT_DIR")"
inside() {
  case "$1/" in "$2"/*) return 0 ;; esac
  return 1
}
if inside "$OUT_ABS" "$PLUGIN_ABS"; then
  die "out-dir is inside the plugin directory: $OUT_ABS"
fi
if inside "$OUT_ABS" "$REPO_ROOT"; then
  die "out-dir is inside the plugin's git work tree: $OUT_ABS"
fi

commit_of() {
  git_in rev-parse --verify --quiet "$1^{commit}" 2>/dev/null || true
}

HEAD_SHA="$(commit_of "$HEAD_REF")"
[ -n "$HEAD_SHA" ] || die "head ref does not resolve to a commit: $HEAD_REF"

abbrev() { git_in rev-parse --short=7 "$1"; }

WARNINGS=""
add_warning() { WARNINGS="${WARNINGS}$*"$'\n'; }

BASE_SHA="$(commit_of "$BASE_REF")"
[ -n "$BASE_SHA" ] || die "base ref does not resolve to a commit: $BASE_REF"

FORK_POINT="$(git_in merge-base "$BASE_SHA" "$HEAD_SHA" 2>/dev/null || true)"
[ -n "$FORK_POINT" ] || die "$BASE_REF and $HEAD_REF share no history"
if [ "$FORK_POINT" != "$BASE_SHA" ]; then
  add_warning "$BASE_REF is not in the history of $HEAD_REF; the diff starts at their merge base"
fi

if [ "$HEAD_SHA" = "$(git_in rev-parse --verify --quiet HEAD 2>/dev/null || true)" ]; then
  if [ -n "$(git_in status --porcelain -- . 2>/dev/null)" ]; then
    add_warning "Uncommitted edits exist in the working tree and are outside this range"
  fi
fi

# For a plugin that lives in a subfolder of a larger repository, count only
# the commits that touch that subfolder.
if [ -n "$PREFIX" ]; then
  COMMITS="$(git_in rev-list --count "$FORK_POINT..$HEAD_SHA" -- .)"
else
  COMMITS="$(git_in rev-list --count "$FORK_POINT..$HEAD_SHA")"
fi

DIFF_OPTS="--no-color --no-ext-diff --no-textconv --find-renames --relative"

mkdir -p "$OUT_ABS"
ROWS="$(mktemp "${TMPDIR:-/tmp}/range-rows.XXXXXX")"
trap 'rm -f "$ROWS"' EXIT

# Prints the new-side line ranges of a file diff as "start-end,start-end".
new_ranges() {
  # shellcheck disable=SC2086
  git_in diff $DIFF_OPTS -U0 "$FORK_POINT" "$HEAD_SHA" -- "$@" |
    awk '
      /^@@ / {
        n = $3; sub(/^\+/, "", n)
        split(n, p, ",")
        start = p[1] + 0
        count = (index(n, ",") ? p[2] + 0 : 1)
        if (count > 0) {
          r = start "-" (start + count - 1)
          out = (out == "" ? r : out "," r)
        }
      }
      END { print out }'
}

FILES=0
PHP=0
# shellcheck disable=SC2086
while IFS= read -r -d '' status; do
  old=""
  case "$status" in
    R*|C*) IFS= read -r -d '' old; IFS= read -r -d '' path ;;
    *) IFS= read -r -d '' path ;;
  esac
  case "$status" in
    A) st="A"; ranges="$(new_ranges "$path")" ;;
    D) st="D"; ranges="" ;;
    R*) st="R"; ranges="$(new_ranges "$old" "$path")" ;;
    C*) st="A"; ranges="$(new_ranges "$path")" ;;
    *) st="M"; ranges="$(new_ranges "$path")" ;;
  esac
  printf '%s\t%s\t%s\n' "$st" "$path" "$ranges" >> "$ROWS"
  FILES=$((FILES + 1))
  case "$path" in *.php) PHP=$((PHP + 1)) ;; esac
done < <(git_in diff $DIFF_OPTS --name-status -z "$FORK_POINT" "$HEAD_SHA")

if [ "$FILES" -eq 0 ]; then
  add_warning "No files changed between the two refs"
fi

BASE_REF="$BASE_REF" BASE_SHA="$BASE_SHA" HEAD_REF="$HEAD_REF" \
HEAD_SHA="$HEAD_SHA" FORK_POINT="$FORK_POINT" COMMITS="$COMMITS" FILES="$FILES" \
WARNINGS="$WARNINGS" ROWS_FILE="$ROWS" OUT_ABS="$OUT_ABS" \
python3 - <<'PYEOF'
import json, os

e = os.environ


changed = []
with open(e["ROWS_FILE"], encoding="utf-8", errors="surrogateescape") as fh:
    for line in fh:
        status, path, ranges = line.rstrip("\n").split("\t")
        spans = [[int(x) for x in r.split("-")] for r in ranges.split(",") if r]
        changed.append({"path": path, "status": status, "lines": spans})

scope = {
    "base_ref": e["BASE_REF"],
    "base_sha": e["BASE_SHA"],
    "head_ref": e["HEAD_REF"],
    "head_sha": e["HEAD_SHA"],
    "fork_point": e["FORK_POINT"],
    "commits": int(e["COMMITS"]),
    "files": int(e["FILES"]),
    "warnings": [w for w in e["WARNINGS"].split("\n") if w],
}

out = e["OUT_ABS"]
for name, doc in (("scope.json", scope), ("changed.json", changed)):
    with open(os.path.join(out, name), "w", encoding="utf-8") as fh:
        json.dump(doc, fh, indent=2, ensure_ascii=False)
        fh.write("\n")
PYEOF

echo "Range: $BASE_REF ($(abbrev "$BASE_SHA")) .. $HEAD_REF ($(abbrev "$HEAD_SHA"))"
echo "Fork point: $(abbrev "$FORK_POINT")"
echo "Commits: $COMMITS · Files changed: $FILES (PHP $PHP)"
while IFS= read -r w; do
  [ -n "$w" ] && echo "WARN: $w"
done <<EOF
$WARNINGS
EOF
echo "Written: $OUT_ABS/scope.json and $OUT_ABS/changed.json"
echo "Audit this range? Answer yes, or give another base and head."
exit 0
