#!/usr/bin/env bash
# Runs every detection pattern in patterns.tsv over a plugin and writes the
# candidate lists that the Manual read and Hotspot pass start from.
#
# Usage: bash sweep.sh <target-dir> <out-dir>
#
# Files: `git ls-files` (tracked and untracked, not ignored) when the target is
# in a git work tree, else find. Skips vendor/, node_modules/, dist/, build/
# and .git/. Reads PHP (.php, .phtml), JS and TS (.js, .jsx, .ts, .tsx, .mjs,
# .cjs) and block.json files. Symbolic links are skipped.
#
# Writes:
#   <out-dir>/hits/<section>-<group>.txt  one "file:line: code" line per hit
#   <out-dir>/sweep.md                    counts per section, bundled code
# Secret-shaped values never appear in full: each written line keeps only the
# first 4 characters of such a value, followed by "…". Hits are candidates:
# read each one in context.
#
# Exit status: 0 = done, 2 = usage error or refused.
# Read-only on the target: every write goes to <out-dir>, which must be
# outside the target.

set -euo pipefail

usage() {
  sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//' >&2
  exit 2
}

die() {
  echo "ERROR: $*" >&2
  exit 2
}

[ "$#" -ge 1 ] || usage
case "$1" in -h|--help) usage ;; esac
[ "$#" -eq 2 ] || usage

TARGET="$1"
OUT_DIR="$2"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
PATTERNS="$HERE/patterns.tsv"

command -v python3 >/dev/null 2>&1 || die "python3 is required"
[ -d "$TARGET" ] || die "target directory not found: $TARGET"
[ -f "$PATTERNS" ] || die "patterns.tsv not found next to the script: $PATTERNS"
TARGET_ABS="$(cd "$TARGET" && pwd -P)"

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
  "$TARGET_ABS"/*) die "out-dir is inside the target: $OUT_ABS" ;;
esac

mkdir -p "$OUT_ABS/hits"

python3 -I - "$TARGET_ABS" "$OUT_ABS" "$PATTERNS" <<'PY'
import fnmatch, json, os, re, subprocess, sys

target, out, patterns_path = sys.argv[1:4]
target = os.path.realpath(target)
out = os.path.realpath(out)
if out == target or out.startswith(target + os.sep):
    sys.exit("ERROR: out-dir is inside the target: " + out)

EXCLUDED_DIRS = {"vendor", "node_modules", "dist", "build", ".git"}
PHP_EXT = (".php", ".phtml")
JS_EXT = (".js", ".jsx", ".ts", ".tsx", ".mjs", ".cjs")
MAX_BYTES = 5 * 1024 * 1024


# ---------------------------------------------------------------- masking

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
PEM_BEGIN = re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----")
PEM_END = re.compile(r"-----END [A-Z ]*PRIVATE KEY-----")


def short(s):
    return s[:4] + "…"


def mask(line):
    for rx in KEY_RES:
        line = rx.sub(lambda m: short(m.group(0)), line)
    line = PEM_RE.sub(lambda m: m.group(1) + short(m.group(2).strip()), line)
    line = URL_CRED_RE.sub(lambda m: m.group(1) + short(m.group(2)) + "@", line)
    line = ASSIGN_RE.sub(lambda m: m.group(1) + short(m.group(2)), line)
    return line


def pem_body_lines(lines):
    """Line numbers (1-based) strictly inside a PRIVATE KEY block."""
    inside, found = False, set()
    for no, text in enumerate(lines, 1):
        if PEM_BEGIN.search(text):
            inside = not PEM_END.search(text)
            continue
        if inside:
            if PEM_END.search(text):
                inside = False
                continue
            found.add(no)
    return found


# --------------------------------------------------------------- patterns

def load_patterns(path):
    rows, header = [], None
    with open(path, encoding="utf-8") as fh:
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
                note = note[m.end():]
            if "all" in scope:
                scope = {"php", "js", "json"}
            rows.append({"section": section, "group": group, "kind": kind,
                         "rx": re.compile(regex), "pre": re.compile(regex, re.MULTILINE),
                         "note": note, "scope": scope,
                         "key": section + "-" + group})
    return rows


PATTERNS = load_patterns(patterns_path)


# ------------------------------------------------------------- file list

def file_type(rel):
    low = rel.lower()
    if low.endswith(PHP_EXT):
        return "php"
    if low.endswith(JS_EXT):
        return "js"
    if os.path.basename(low) == "block.json":
        return "json"
    return None


def excluded(rel):
    parts = rel.split("/")
    return any(p in EXCLUDED_DIRS for p in parts[:-1])


def git_files():
    env = dict(os.environ, GIT_OPTIONAL_LOCKS="0")
    base = ["git", "-C", target, "-c", "core.fsmonitor=false", "-c", "core.untrackedCache=false"]
    try:
        r = subprocess.run(base + ["rev-parse", "--is-inside-work-tree"], capture_output=True, text=True, env=env, timeout=60)
        if r.returncode != 0 or r.stdout.strip() != "true":
            return None
        r = subprocess.run(base + ["ls-files", "-z", "--cached", "--others", "--exclude-standard"],
                           capture_output=True, env=env, timeout=300)
        if r.returncode != 0:
            return None
    except (OSError, subprocess.SubprocessError):
        return None
    names = [n.decode("utf-8", "replace") for n in r.stdout.split(b"\0") if n]
    return sorted(set(names))


def find_files():
    found = []
    for dirpath, dirnames, filenames in os.walk(target):
        dirnames[:] = sorted(d for d in dirnames if d not in EXCLUDED_DIRS and not os.path.islink(os.path.join(dirpath, d)))
        for f in filenames:
            found.append(os.path.relpath(os.path.join(dirpath, f), target).replace(os.sep, "/"))
    return sorted(found)


def scoped(names):
    keep = []
    for rel in names:
        if excluded(rel) or file_type(rel) is None:
            continue
        full = os.path.join(target, rel)
        if os.path.islink(full) or not os.path.isfile(full):
            continue
        real = os.path.realpath(full)
        if not real.startswith(target + os.sep):
            continue
        keep.append(rel)
    return keep


listed = git_files()
list_source = "git ls-files (tracked and untracked, not ignored)"
files = scoped(listed) if listed is not None else None
if files is None:
    list_source = "find (target is not in a git work tree)"
    files = scoped(find_files())
elif not files:
    alt = scoped(find_files())
    if alt:
        list_source = "find (git ls-files listed no files in scope)"
        files = alt


def read_text(rel):
    full = os.path.join(target, rel)
    try:
        if os.path.getsize(full) > MAX_BYTES:
            return None
        with open(full, "rb") as fh:
            return fh.read().decode("utf-8", "replace")
    except OSError:
        return None


# ------------------------------------------------------------------ scan

hits = {p["key"]: [] for p in PATTERNS}
texts = {}
skipped_large = []
for rel in files:
    text = read_text(rel)
    if text is None:
        skipped_large.append(rel)
        continue
    ftype = file_type(rel)
    texts[rel] = (ftype, text)
    lines = text.split("\n")
    pem = pem_body_lines(lines)
    # A MULTILINE search of the whole file finds every row that can match a
    # line, so the per-line loop only runs the rows that passed it.
    rows = [p for p in PATTERNS if ftype in p["scope"] and p["pre"].search(text)]
    if not rows:
        continue
    for no, line in enumerate(lines, 1):
        if not line.strip():
            continue
        matched = [p for p in rows if p["rx"].search(line)]
        if not matched:
            continue
        code = line.strip()
        code = short(code) if no in pem else mask(code)
        code = code[:200]
        for p in matched:
            hits[p["key"]].append("%s:%d: %s" % (rel, no, code))

hits_dir = os.path.join(out, "hits")
os.makedirs(hits_dir, exist_ok=True)
wanted = set()
for p in PATTERNS:
    name = p["key"] + ".txt"
    wanted.add(name)
    with open(os.path.join(hits_dir, name), "w", encoding="utf-8") as fh:
        for h in hits[p["key"]]:
            fh.write(mask(h) + "\n")
# Remove hit files from an earlier run whose pattern row no longer exists.
for name in os.listdir(hits_dir):
    if re.match(r"^[0-9][0-9.]*-[a-z0-9-]+\.txt$", name) and name not in wanted:
        os.remove(os.path.join(hits_dir, name))


# ---------------------------------------------------------- bundled code

def ignore_match(path, pat):
    anchored = pat.startswith("/") or "/" in pat.rstrip("/")
    p = pat.strip("/")
    if not p:
        return False
    parts = path.split("/")
    for k in range(1, len(parts) + 1):
        pre = "/".join(parts[:k])
        if anchored and fnmatch.fnmatchcase(pre, p):
            return True
        if not anchored and fnmatch.fnmatchcase(parts[k - 1], p):
            return True
    return False


def read_rules():
    rules = []
    dist = os.path.join(target, ".distignore")
    if os.path.isfile(dist):
        for line in open(dist, encoding="utf-8", errors="replace"):
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            neg = line.startswith("!")
            rules.append(("distignore", line[1:] if neg else line, neg))
    attrs = os.path.join(target, ".gitattributes")
    if os.path.isfile(attrs):
        for line in open(attrs, encoding="utf-8", errors="replace"):
            parts = line.split()
            if len(parts) < 2 or parts[0].startswith("#"):
                continue
            if "export-ignore" in parts[1:]:
                rules.append(("gitattributes", parts[0], False))
            elif "-export-ignore" in parts[1:] or "!export-ignore" in parts[1:]:
                rules.append(("gitattributes", parts[0], True))
    return rules


RULES = read_rules()


def excluded_by(path):
    hit = {}
    for src, pat, neg in RULES:
        if ignore_match(path, pat):
            hit[src] = None if neg else pat
    for src in ("distignore", "gitattributes"):
        if hit.get(src):
            return ".distignore" if src == "distignore" else "export-ignore in .gitattributes"
    return None


def load_json(rel):
    try:
        with open(os.path.join(target, rel), encoding="utf-8") as fh:
            return json.load(fh)
    except (OSError, ValueError):
        return None


composer_rows, composer_note = [], None
lock = load_json("composer.lock")
if lock is None:
    composer_note = "No composer.lock at the target root." if not os.path.isfile(os.path.join(target, "composer.lock")) else "composer.lock could not be parsed."
else:
    cj = load_json("composer.json") or {}
    vendor_dir = ((cj.get("config") or {}).get("vendor-dir") or "vendor").strip("/")
    installer_paths = (cj.get("extra") or {}).get("installer-paths") or {}

    def install_path(pkg):
        name = pkg.get("name", "")
        vendor, _, short_name = name.partition("/")
        for tpl, sel in installer_paths.items():
            for s in sel if isinstance(sel, list) else []:
                if s == name or s == "type:" + str(pkg.get("type", "")) or s == "vendor:" + vendor:
                    return tpl.replace("{$name}", short_name).replace("{$vendor}", vendor).strip("/")
        return vendor_dir + "/" + name

    for dev, key in ((False, "packages"), (True, "packages-dev")):
        for pkg in lock.get(key) or []:
            path = install_path(pkg)
            if dev:
                released, why = "no", "dev-only"
            else:
                rule = excluded_by(path)
                if rule:
                    kind = "excluded-by-distignore" if rule == ".distignore" else "export-ignore"
                    released, why = "no", "%s (%s)" % (kind, path)
                else:
                    released, why = "yes", "included (%s)" % path
            composer_rows.append((pkg.get("name", "?"), str(pkg.get("version", "?")), released, why))

npm_rows, npm_note = [], None
plock = load_json("package-lock.json")
if plock is None:
    npm_note = "No package-lock.json at the target root." if not os.path.isfile(os.path.join(target, "package-lock.json")) else "package-lock.json could not be parsed."
else:
    pkgs = plock.get("packages") or {}
    rootpkg = pkgs.get("") or load_json("package.json") or {}
    if rootpkg.get("dependencies") or rootpkg.get("devDependencies"):
        for kind, key in (("dependency", "dependencies"), ("devDependency", "devDependencies")):
            for name in sorted(rootpkg.get(key) or {}):
                info = pkgs.get("node_modules/" + name) or (plock.get("dependencies") or {}).get(name) or {}
                npm_rows.append((name, str(info.get("version", "?")), kind))
    else:
        for name, info in sorted((plock.get("dependencies") or {}).items()):
            npm_rows.append((name, str(info.get("version", "?")), "devDependency" if info.get("dev") else "dependency"))
other_locks = [f for f in ("yarn.lock", "pnpm-lock.yaml") if os.path.isfile(os.path.join(target, f))]


# --------------------------------------------------------------- summary

def cell(s):
    return str(s).replace("|", "\\|")


L = []
counts_by_type = {"php": 0, "js": 0, "json": 0}
for rel in texts:
    counts_by_type[texts[rel][0]] += 1
total_hits = sum(len(v) for v in hits.values())
groups_hit = sum(1 for v in hits.values() if v)

L.append("# Sweep summary")
L.append("")
L.append("- Target: `%s`" % os.path.basename(target))
L.append("- File list: %s" % list_source)
L.append("- Files scanned: %d (PHP %d, JS/TS %d, block.json %d)" % (len(texts), counts_by_type["php"], counts_by_type["js"], counts_by_type["json"]))
L.append("- Skipped folders: vendor/, node_modules/, dist/, build/, .git/")
if skipped_large:
    L.append("- Skipped (over 5 MB or unreadable): %s" % ", ".join("`%s`" % s for s in skipped_large))
L.append("- Pattern rows: %d; hits: %d in %d groups" % (len(PATTERNS), total_hits, groups_hit))
L.append("- Hits are candidates. Read each one in context before it becomes a finding.")
L.append("- Secret-shaped values are shown as their first 4 characters plus \"…\".")
L.append("")
L.append("## Hits per checklist section")
L.append("")
L.append("Zero rows are listed so the report can fill \"Sections audited\".")
L.append("")
L.append("| Section | Group | Kind | Hits | Files | Hit file |")
L.append("|---|---|---|---|---|---|")
for p in PATTERNS:
    h = hits[p["key"]]
    nfiles = len({x.split(":", 1)[0] for x in h})
    L.append("| %s | %s | %s | %d | %d | hits/%s.txt |" % (p["section"], p["group"], p["kind"], len(h), nfiles, p["key"]))
L.append("")
L.append("## Bundled code")
L.append("")
L.append("### composer.lock")
L.append("")
if composer_note:
    L.append(composer_note)
else:
    L.append("Released is no for packages-dev and for install paths matched by .distignore or by `export-ignore` in .gitattributes. Every other package is included.")
    L.append("")
    if composer_rows:
        L.append("| Package | Version | Released | Reason |")
        L.append("|---|---|---|---|")
        for row in composer_rows:
            L.append("| %s | %s | %s | %s |" % tuple(cell(c) for c in row))
    else:
        L.append("The lockfile lists no packages.")
L.append("")
L.append("### package-lock.json")
L.append("")
if npm_note:
    L.append(npm_note)
elif npm_rows:
    L.append("| Package | Version | Type |")
    L.append("|---|---|---|")
    for row in npm_rows:
        L.append("| %s | %s | %s |" % tuple(cell(c) for c in row))
else:
    L.append("The lockfile lists no top-level dependencies.")
if other_locks:
    L.append("")
    L.append("Also present, not parsed: %s." % ", ".join("`%s`" % f for f in other_locks))
L.append("")

with open(os.path.join(out, "sweep.md"), "w", encoding="utf-8") as fh:
    fh.write("\n".join(mask(x) for x in L))

print("Sweep: %d files, %d hits in %d of %d groups. Wrote %s and %s/"
      % (len(texts), total_hits, groups_hit, len(PATTERNS),
         os.path.join(out, "sweep.md"), hits_dir))
PY
