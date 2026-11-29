#!/usr/bin/env bash
# Compares two points in a plugin's history and reports what happened to its
# safety checks: checks that vanished, checks that got weaker, new ways into
# the code, and changed dependencies.
#
# Usage: bash guard-delta.sh <repo-dir> <base>..<head> <out-dir>
#        bash guard-delta.sh <repo-dir> --scope <scope.json> <out-dir>
#
#   <base>..<head>  Diff base against head. <base>...<head> diffs from their
#                   merge base.
#   --scope         Take the range from a scope.json written by range.sh
#                   (fork_point, or base_sha, up to head_sha).
#
# When <repo-dir> is a subfolder of the work tree, only that subfolder is
# compared. Each changed line is reduced to a key: comments (//, # and
# /* */) and all whitespace are removed. A removed line whose key also
# occurs among the added lines is treated as unchanged, so relocated,
# re-indented or re-commented code raises nothing. Surviving lines are
# tested against patterns.tsv in this folder.
#
# Writes <out-dir>/guard-delta.md; each item reads "file:line — code".
# Exit status: 0 = done, 2 = usage error or refused.
# Only git diff, show, rev-parse and merge-base touch the repository.

set -euo pipefail

usage() {
  sed -n '2,23p' "$0" | sed 's/^# \{0,1\}//' >&2
  exit 2
}

die() {
  echo "ERROR: $*" >&2
  exit 2
}

[ "$#" -ge 1 ] || usage
case "$1" in -h|--help) usage ;; esac

SCOPE_FILE=""
POS=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --scope) [ "$#" -ge 2 ] || die "--scope needs a file"; SCOPE_FILE="$2"; shift 2 ;;
    -h|--help) usage ;;
    *) POS+=("$1"); shift ;;
  esac
done

RANGE=""
if [ -n "$SCOPE_FILE" ]; then
  [ "${#POS[@]}" -eq 2 ] || usage
  REPO_DIR="${POS[0]}"
  OUT_DIR="${POS[1]}"
  [ -f "$SCOPE_FILE" ] || die "scope file not found: $SCOPE_FILE"
else
  [ "${#POS[@]}" -eq 3 ] || usage
  REPO_DIR="${POS[0]}"
  RANGE="${POS[1]}"
  OUT_DIR="${POS[2]}"
  case "$RANGE" in *..*) ;; *) die "range must read <base>..<head>: $RANGE" ;; esac
fi

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
PATTERNS="$HERE/patterns.tsv"
command -v git >/dev/null 2>&1 || die "git is required"
command -v python3 >/dev/null 2>&1 || die "python3 is required"
[ -f "$PATTERNS" ] || die "patterns.tsv not found next to the script: $PATTERNS"
[ -d "$REPO_DIR" ] || die "repository directory not found: $REPO_DIR"
REPO_ABS="$(cd "$REPO_DIR" && pwd -P)"

export GIT_OPTIONAL_LOCKS=0
if [ "$(git -C "$REPO_ABS" rev-parse --is-inside-work-tree 2>/dev/null || true)" != "true" ]; then
  die "not a git work tree: $REPO_DIR"
fi
TOP_ABS="$(cd "$(git -C "$REPO_ABS" rev-parse --show-toplevel)" && pwd -P)"

# Resolve the out-dir to a physical path before it exists, so that the check
# also catches a path that goes through a symbolic link.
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
case "$OUT_ABS/" in
  "$REPO_ABS"/*) die "out-dir is inside the repository directory: $OUT_ABS" ;;
  "$TOP_ABS"/*) die "out-dir is inside the git work tree: $OUT_ABS" ;;
esac
SCOPE_ABS=""
if [ -n "$SCOPE_FILE" ]; then
  SCOPE_ABS="$(cd "$(dirname "$SCOPE_FILE")" && pwd -P)/$(basename "$SCOPE_FILE")"
fi

mkdir -p "$OUT_ABS"

python3 -I - "$REPO_ABS" "$OUT_ABS" "$PATTERNS" "$RANGE" "$SCOPE_ABS" <<'PY'
import json, os, re, subprocess, sys
from collections import Counter

repo, out, patterns_path, range_arg, scope_path = sys.argv[1:6]

GIT = ["git", "-C", repo, "-c", "core.fsmonitor=false", "-c", "core.quotePath=false"]
DIFF_OPTS = ["--no-color", "--no-ext-diff", "--no-textconv", "--find-renames", "--relative"]


def git(args, check=True):
    r = subprocess.run(GIT + args, capture_output=True, timeout=600)
    if check and r.returncode != 0:
        sys.stderr.write("ERROR: git %s failed: %s\n" % (" ".join(args[:2]), r.stderr.decode("utf-8", "replace").strip()))
        sys.exit(2)
    return r


def commit(ref):
    r = git(["rev-parse", "--verify", "--quiet", ref + "^{commit}"], check=False)
    sha = r.stdout.decode().strip()
    if r.returncode != 0 or not sha:
        sys.stderr.write("ERROR: does not resolve to a commit: %s\n" % ref)
        sys.exit(2)
    return sha


# ----------------------------------------------------------------- range

if scope_path:
    try:
        with open(scope_path, encoding="utf-8") as fh:
            scope = json.load(fh)
    except (OSError, ValueError) as exc:
        sys.stderr.write("ERROR: cannot read %s: %s\n" % (scope_path, exc))
        sys.exit(2)
    head_ref = scope.get("head_sha") if isinstance(scope, dict) else ""
    base_ref = (scope.get("fork_point") or scope.get("base_sha")) if isinstance(scope, dict) else ""
    if not head_ref or not base_ref:
        sys.stderr.write("ERROR: the scope file needs head_sha and fork_point or base_sha\n")
        sys.exit(2)
    base, head = commit(base_ref), commit(head_ref)
    range_label = "fork_point..head_sha from scope.json"
else:
    if "..." in range_arg:
        a, b = range_arg.split("...", 1)
        a, b = commit(a or "HEAD"), commit(b or "HEAD")
        base = git(["merge-base", a, b]).stdout.decode().strip()
        head = b
    else:
        a, b = range_arg.split("..", 1)
        base, head = commit(a or "HEAD"), commit(b or "HEAD")
    range_label = range_arg


# -------------------------------------------------------------- masking

KEY_RES = [
    re.compile(r"AKIA[0-9A-Z]{16}"),
    re.compile(r"AIza[0-9A-Za-z_\-]{35}"),
    re.compile(r"sk_live_[0-9A-Za-z]{10,}"),
    re.compile(r"gh[pousr]_[A-Za-z0-9]{20,}"),
    re.compile(r"glpat-[A-Za-z0-9_\-]{20,}"),
    re.compile(r"xox[baprs]-[A-Za-z0-9\-]{10,}"),
]
ASSIGN_RE = re.compile(
    r"""(?i)((?:password|passwd|secret|token|api[_-]?key|apikey|auth[_-]?key|private[_-]?key)\w*['"]?\s*(?:=>|=|:|,)\s*['"])([^'"\s]{5,})""")
URL_CRED_RE = re.compile(r"""([a-zA-Z][a-zA-Z0-9+.\-]*://)([^/\s:@'"]+:[^/\s@'"]+)@""")
PEM_RE = re.compile(r"(-----BEGIN [A-Z ]*PRIVATE KEY-----)(.*\S.*)")
BASE64_LINE = re.compile(r"^[A-Za-z0-9+/=]{40,}$")


def short(s):
    return s[:4] + "…"


def mask(line):
    if BASE64_LINE.match(line.strip()):
        return short(line.strip())
    for rx in KEY_RES:
        line = rx.sub(lambda m: short(m.group(0)), line)
    line = PEM_RE.sub(lambda m: m.group(1) + short(m.group(2).strip()), line)
    line = URL_CRED_RE.sub(lambda m: m.group(1) + short(m.group(2)) + "@", line)
    line = ASSIGN_RE.sub(lambda m: m.group(1) + short(m.group(2)), line)
    return line


# ------------------------------------------------------------- patterns

PATTERNS = []
header = None
with open(patterns_path, encoding="utf-8") as fh:
    for raw in fh:
        line = raw.rstrip("\n")
        if not line.strip() or line.startswith("#"):
            continue
        cols = line.split("\t")
        if header is None:
            header = cols
            continue
        if len(cols) < 5:
            continue
        section, group, kind, regex, note = cols[:5]
        scope = {"php"}
        m = re.match(r"\[([a-z,]+)\]\s*", note)
        if m:
            scope = set(m.group(1).split(","))
        if "all" in scope:
            scope = {"php", "js", "json"}
        PATTERNS.append({"section": section, "group": group, "kind": kind, "rx": re.compile(regex), "scope": scope})

EXCLUDED_DIRS = {"vendor", "node_modules", "dist", "build", ".git"}


def file_type(path):
    low = path.lower()
    if low.endswith((".php", ".phtml")):
        return "php"
    if low.endswith((".js", ".jsx", ".ts", ".tsx", ".mjs", ".cjs")):
        return "js"
    if os.path.basename(low) == "block.json":
        return "json"
    return None


def in_excluded_dir(path):
    return any(p in EXCLUDED_DIRS for p in path.split("/")[:-1])


def tags(path, code, kind):
    ftype = file_type(path)
    if ftype is None or in_excluded_dir(path):
        return []
    return ["%s %s" % (p["section"], p["group"]) for p in PATTERNS
            if p["kind"] == kind and ftype in p["scope"] and p["rx"].search(code)]


# ----------------------------------------------------------------- diff

def code_key(code):
    """Code with comments and whitespace removed; quoted text is kept whole."""
    kept, quote, i, n = [], None, 0, len(code)
    while i < n:
        ch = code[i]
        if quote:
            kept.append(ch)
            if ch == "\\" and i + 1 < n:
                kept.append(code[i + 1])
                i += 1
            elif ch == quote:
                quote = None
        elif ch in "'\"`":
            quote = ch
            kept.append(ch)
        elif code.startswith("//", i) or (ch == "#" and not code.startswith("#[", i)):
            break
        elif code.startswith("/*", i):
            end = code.find("*/", i + 2)
            if end < 0:
                break
            i = end + 1
        else:
            kept.append(ch)
        i += 1
    key = re.sub(r"\s+", "", "".join(kept))
    return "" if key.startswith("*") else key


def unquote(path):
    if len(path) >= 2 and path[0] == '"' and path[-1] == '"':
        raw = path[1:-1].encode("latin-1", "backslashreplace").decode("unicode_escape")
        return raw.encode("latin-1", "replace").decode("utf-8", "replace")
    return path


diff = git(["diff"] + DIFF_OPTS + ["-U0", base, head]).stdout.decode("utf-8", "replace")
removed, added = [], []          # (path, line, code, key)
old_path = new_path = None
old_no = new_no = 0
for line in diff.split("\n"):
    if line.startswith("diff --git "):
        old_path = new_path = None
        continue
    if line.startswith("--- "):
        p = line[4:].rstrip("\t")
        old_path = None if p == "/dev/null" else unquote(p)[2:] if unquote(p).startswith("a/") else unquote(p)
        continue
    if line.startswith("+++ "):
        p = line[4:].rstrip("\t")
        new_path = None if p == "/dev/null" else unquote(p)[2:] if unquote(p).startswith("b/") else unquote(p)
        continue
    m = re.match(r"^@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@", line)
    if m:
        old_no, new_no = int(m.group(1)), int(m.group(2))
        continue
    if line.startswith("-") and old_path is not None:
        code = line[1:]
        key = code_key(code)
        if key:
            removed.append((old_path, old_no, code.strip(), key))
        old_no += 1
    elif line.startswith("+") and new_path is not None:
        code = line[1:]
        key = code_key(code)
        if key:
            added.append((new_path, new_no, code.strip(), key))
        new_no += 1

# A key present on both sides cancels out one removed and one added line.
r_count, a_count = Counter(x[3] for x in removed), Counter(x[3] for x in added)
pairs = {k: min(r_count[k], a_count.get(k, 0)) for k in r_count}
cancelled = sum(pairs.values())


def keep(items):
    left, kept = dict(pairs), []
    for item in items:
        if left.get(item[3], 0) > 0:
            left[item[3]] -= 1
            continue
        kept.append(item)
    return kept


removed_left, added_left = keep(removed), keep(added)

status_raw = git(["diff"] + DIFF_OPTS + ["--name-status", "-z", base, head]).stdout.decode("utf-8", "replace").split("\0")
changes = []    # (status, path, old)
i = 0
while i < len(status_raw):
    st = status_raw[i]
    if not st:
        i += 1
        continue
    if st[0] in "RC":
        changes.append((st[0], status_raw[i + 2], status_raw[i + 1]))
        i += 3
    else:
        changes.append((st[0], status_raw[i + 1], None))
        i += 2


def item(path, no, code, tag_list, extra=""):
    code = mask(code)[:200]
    s = "- %s:%d — %s" % (path, no, code)
    if tag_list:
        s += "  [%s]" % ", ".join(tag_list)
    return s + extra


# ------------------------------------------- checks that disappeared

sec1 = []
for path, no, code, _ in removed_left:
    t = tags(path, code, "guard")
    if t:
        sec1.append(item(path, no, code, t))

# ------------------------------------------- checks made weaker

CAP_RANK = {"manage_options": 5, "edit_others_posts": 4, "publish_posts": 3, "edit_posts": 2, "read": 1}
CAP_RE = re.compile(r"""\bcurrent_user_can\s*\(\s*['"]([a-z_]+)['"]""")
PUBLIC_CB_RE = re.compile(r"""['"]permission_callback['"]\s*=>\s*(['"]__return_true['"]|function\s*\(\s*\)\s*\{\s*return\s+true\s*;?\s*\}|fn\s*\(\s*\)\s*=>\s*true\b)""")
NONCE_DISCARDED_RE = re.compile(r"^wp_verify_nonce\s*\(")
REFERER_NODIE_RE = re.compile(r"^check_ajax_referer\s*\([^;]*,\s*false\s*\)\s*;")

sec2 = []
removed_caps = {}
renamed_to = {old: path for st, path, old in changes if st == "R"}
for old_path, no, code, _ in removed_left:
    path = renamed_to.get(old_path, old_path)
    if file_type(path) != "php" or in_excluded_dir(path):
        continue
    for cap in CAP_RE.findall(code):
        if cap in CAP_RANK:
            best = removed_caps.get(path)
            if best is None or CAP_RANK[cap] > CAP_RANK[best[0]]:
                removed_caps[path] = (cap, no)
for path, no, code, _ in added_left:
    if file_type(path) != "php" or in_excluded_dir(path):
        continue
    for cap in CAP_RE.findall(code):
        was = removed_caps.get(path)
        if was and cap in CAP_RANK and CAP_RANK[cap] < CAP_RANK[was[0]]:
            sec2.append(item(path, no, code, ["1.3 capability"], " (was '%s' at old line %d)" % was))
            break
    if PUBLIC_CB_RE.search(code):
        sec2.append(item(path, no, code, ["1.1 public-permission"], " (route open to every visitor)"))
    stripped = code.strip()
    if NONCE_DISCARDED_RE.match(stripped):
        sec2.append(item(path, no, code, ["2.2 nonce-ignored"], " (result not used)"))
    elif REFERER_NODIE_RE.match(stripped):
        sec2.append(item(path, no, code, ["2.2 ajax-referer-nodie"], " (die = false, result not used)"))

# ------------------------------------------- new ways in

_DEF = r"""defined\s*\(\s*['"](?:WPINC|ABSPATH|WP_UNINSTALL_PLUGIN)['"]\s*\)"""
_STOP = r"(?:exit|die|return|wp_die)\b"
DIRECT_ACCESS_RES = [
    # defined( 'ABSPATH' ) || exit;   defined( 'ABSPATH' ) or die( ... );
    re.compile(_DEF + r"\s*(?:\|\||\bor\b)\s*" + _STOP),
    # ! defined( 'ABSPATH' ) && exit;
    re.compile(r"!\s*" + _DEF + r"\s*(?:&&|\band\b)\s*" + _STOP),
    # if ( ! defined( 'ABSPATH' ) ) { exit; }   and the brace-less form
    re.compile(r"\bif\s*\(\s*!\s*" + _DEF + r"\s*\)\s*\{?\s*" + _STOP),
    # if ( defined( 'ABSPATH' ) ) { ...whole file... }
    re.compile(r"\bif\s*\(\s*" + _DEF + r"\s*\)"),
]


def has_direct_access_guard(text):
    return any(rx.search(text) for rx in DIRECT_ACCESS_RES)


sec3 = []
for path, no, code, _ in added_left:
    t = tags(path, code, "route")
    if t:
        sec3.append(item(path, no, code, t))
for st, path, _ in changes:
    if st not in "AC" or file_type(path) != "php" or in_excluded_dir(path):
        continue
    r = git(["show", "%s:./%s" % (head, path)], check=False)
    text = r.stdout.decode("utf-8", "replace") if r.returncode == 0 else ""
    if not has_direct_access_guard(text):
        sec3.append("- %s:1 — new PHP file without a WPINC, ABSPATH or WP_UNINSTALL_PLUGIN check" % path)

# ------------------------------------------- dependency changes

LOCKFILES = {"composer.lock", "package-lock.json", "yarn.lock", "pnpm-lock.yaml"}
LIB_RE = re.compile(r"(^|/)(vendor|node_modules|lib|assets/vendor)/")


def lib_root(path):
    m = LIB_RE.search(path)
    rest = path[m.end():].split("/")
    prefix = path[:m.end()]
    if m.group(2) == "vendor" and len(rest) > 2:
        return prefix + "/".join(rest[:2])
    if m.group(2) == "node_modules" and rest[0].startswith("@") and len(rest) > 2:
        return prefix + "/".join(rest[:2])
    return prefix + rest[0] if len(rest) > 1 else prefix.rstrip("/")


def show_json(rev, path):
    r = git(["show", "%s:./%s" % (rev, path)], check=False)
    if r.returncode != 0:
        return None
    try:
        return json.loads(r.stdout.decode("utf-8", "replace"))
    except ValueError:
        return None


def lock_versions(data, name):
    found = {}
    if not data:
        return found
    if name == "composer.lock":
        for key in ("packages", "packages-dev"):
            for pkg in data.get(key) or []:
                found[pkg.get("name", "?")] = str(pkg.get("version", "?"))
    else:
        for key, info in (data.get("packages") or {}).items():
            if key.startswith("node_modules/") and isinstance(info, dict):
                found[key[len("node_modules/"):]] = str(info.get("version", "?"))
        if not found:
            for key, info in (data.get("dependencies") or {}).items():
                if isinstance(info, dict):
                    found[key] = str(info.get("version", "?"))
    return found


sec4 = []
libs = {}
for st, path, old in changes:
    name = os.path.basename(path)
    if name in LOCKFILES:
        label = {"A": "added", "D": "deleted", "R": "renamed", "C": "copied"}.get(st, "modified")
        sec4.append("- %s — %s" % (path, label))
        if name in ("composer.lock", "package-lock.json"):
            before = lock_versions(show_json(base, old or path) if st != "A" else None, name)
            after = lock_versions(show_json(head, path) if st != "D" else None, name)
            for pkg in sorted(set(before) | set(after)):
                if pkg not in before:
                    sec4.append("  - added %s %s" % (pkg, after[pkg]))
                elif pkg not in after:
                    sec4.append("  - removed %s %s" % (pkg, before[pkg]))
                elif before[pkg] != after[pkg]:
                    sec4.append("  - changed %s %s to %s" % (pkg, before[pkg], after[pkg]))
        continue
    if LIB_RE.search(path):
        root = lib_root(path)
        libs.setdefault(root, Counter())[st] += 1
for root in sorted(libs):
    c = libs[root]
    detail = ", ".join("%s %d" % (k, c[k]) for k in sorted(c))
    sec4.append("- %s — %d files (%s)" % (root, sum(c.values()), detail))

# ---------------------------------------------------------------- write

L = ["# Guard delta", ""]
L.append("- Range: %s (%s..%s)" % (range_label, base[:7], head[:7]))
L.append("- Files changed: %d; lines removed: %d; lines added: %d; line pairs cancelled as unchanged: %d"
         % (len(changes), len(removed), len(added), cancelled))
L.append("- Skipped folders in the first three sections: vendor/, node_modules/, dist/, build/")
L.append("- Items are candidates. Read each one in the diff before it becomes a finding.")
L.append("")
for title, items, empty in (
        ("Checks that disappeared", sec1, "No check lines were removed."),
        ("Checks made weaker", sec2, "No check was weakened."),
        ("New ways in", sec3, "No new ways in."),
        ("Dependency changes", sec4, "No lockfile or bundled library changed.")):
    L.append("## " + title)
    L.append("")
    L.extend(items if items else [empty])
    L.append("")
n4 = sum(1 for s in sec4 if s.startswith("- "))
L.append("## Counts")
L.append("")
L.append("Checks that disappeared: %d. Checks made weaker: %d. New ways in: %d. Dependency changes: %d."
         % (len(sec1), len(sec2), len(sec3), n4))
L.append("")

with open(os.path.join(out, "guard-delta.md"), "w", encoding="utf-8") as fh:
    fh.write("\n".join(L))
print("Guard delta: %d disappeared, %d weaker, %d new ways in, %d dependency changes. Wrote %s"
      % (len(sec1), len(sec2), len(sec3), n4, os.path.join(out, "guard-delta.md")))
PY
