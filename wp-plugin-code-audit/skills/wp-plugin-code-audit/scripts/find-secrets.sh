#!/usr/bin/env bash
# Looks for credentials that were committed to a plugin or project, both in
# the files of the working tree and in the git history. No output file ever
# holds a full secret: a masked value keeps its first 4 characters plus "…".
#
# Usage: bash find-secrets.sh <target-dir> <out-dir> [--tree] [--history] [--rev-range <a>..<b>]
#
# Without a mode flag the script scans the tree, and also the history when the
# target is a git work tree. --rev-range restricts the history pass to that
# range and turns the history pass on.
# Writes <out-dir>/secrets.tsv and <out-dir>/sensitive-files.txt, and
# <out-dir>/gitleaks-redacted.json when gitleaks is installed. Prints the hit
# count of every class.
# Exit status: 0 = scan finished (with or without findings), 2 = usage error.
# Nothing in the target is modified, and an out-dir inside the target is refused.

set -uo pipefail

usage() {
  sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'
  exit 2
}

[ "$#" -lt 2 ] && usage
case "$1" in -h|--help) usage ;; esac

TARGET_IN="$1"
OUT_IN="$2"
shift 2
WANT_TREE=0
WANT_HISTORY=0
RANGE=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --tree) WANT_TREE=1; shift ;;
    --history) WANT_HISTORY=1; shift ;;
    --rev-range)
      RANGE="${2:-}"
      [ -z "$RANGE" ] && { echo "--rev-range needs <a>..<b>" >&2; exit 2; }
      WANT_HISTORY=1
      shift 2 ;;
    *) echo "Unknown argument: $1" >&2; exit 2 ;;
  esac
done

if [ ! -d "$TARGET_IN" ]; then
  echo "Target is not a directory: $TARGET_IN" >&2
  exit 2
fi
TARGET="$(cd "$TARGET_IN" && pwd -P)"

# Resolves a path that may not exist yet: the deepest existing ancestor is
# resolved with pwd -P and the missing part is appended.
resolve_path() {
  local p="$1" rest=""
  case "$p" in /*) ;; *) p="$PWD/$p" ;; esac
  while [ ! -d "$p" ]; do
    rest="/$(basename "$p")$rest"
    p="$(dirname "$p")"
  done
  printf '%s%s\n' "$(cd "$p" && pwd -P)" "$rest"
}

OUT="$(resolve_path "$OUT_IN")"
case "$OUT/" in
  "$TARGET"/*)
    echo "Refusing: out-dir $OUT is inside the target $TARGET. Choose a path outside it." >&2
    exit 2 ;;
esac
mkdir -p "$OUT" || { echo "Cannot create out-dir: $OUT" >&2; exit 2; }

IS_GIT=0
if command -v git >/dev/null 2>&1 \
  && [ "$(git -C "$TARGET" rev-parse --is-inside-work-tree 2>/dev/null)" = "true" ]; then
  IS_GIT=1
fi

if [ "$WANT_TREE" -eq 0 ] && [ "$WANT_HISTORY" -eq 0 ]; then
  WANT_TREE=1
  WANT_HISTORY=1
fi

NOTES=""
note() { NOTES="${NOTES}NOTE: $1"$'\n'; }

if [ "$WANT_HISTORY" -eq 1 ] && [ "$IS_GIT" -eq 0 ]; then
  WANT_HISTORY=0
  note "history scan skipped: the target is not a git work tree (for example a plugin zip)."
fi

# --- Patterns ----------------------------------------------------------------
# POSIX ERE only, so the same strings work in grep -E and bash =~.
#
# Token classes: the value is the match itself.
RE_CLOUD='AIza[0-9A-Za-z_-]{35}|(AKIA|ASIA)[0-9A-Z]{16}|gh[pousr]_[0-9A-Za-z]{20,}|glpat-[0-9A-Za-z_-]{20,}|[rs]k_live_[0-9A-Za-z]{10,}|xox[abprs]-[0-9A-Za-z-]{10,}'
RE_PUBLIC='6L[0-9A-Za-z_-]{38}|AW-[0-9]{9,11}|G-[0-9A-Z]{10}|GTM-[0-9A-Z]{6,8}|UA-[0-9]{4,10}-[0-9]{1,4}|pk_live_[0-9A-Za-z]{10,}'
RE_PRIVKEY='-----BEGIN ([A-Z0-9]+ )*PRIVATE KEY( BLOCK)?-----'
# scheme://user:password@host. Group 2 is the scheme, group 4 the password.
RE_URL='(^|[^[:alnum:]+.-])([[:alpha:]][[:alnum:]+.-]*)://([^[:space:]/:@"'"'"']+):([^[:space:]/@"'"'"']+)@'
RE_DB_SCHEMES='^(mysql|mysqli|mariadb|postgres|postgresql|pgsql|mongodb|mongodb\+srv|redis|rediss|smtp|smtps|amqp|amqps)$'
# Assignment classes: a key name (a whole identifier), a separator, a value.
RE_KEY_DB='[A-Za-z0-9_-]*(db|database|mysql|smtp|mail)_?(password|passwd|pass|pwd)[A-Za-z0-9_-]*'
RE_KEY_SALT='[A-Za-z0-9_-]*(AUTH|LOGGED_IN|NONCE)_(KEY|SALT)[A-Za-z0-9_-]*'
RE_KEY_LICENCE='[A-Za-z0-9_-]*licen[cs]e[A-Za-z0-9_-]*'
RE_KEY_GENERIC='[A-Za-z0-9_-]*(password|passwd|secret|token|api[_-]?key|apikey)[A-Za-z0-9_-]*'
SALT_NAMES=' AUTH_KEY SECURE_AUTH_KEY LOGGED_IN_KEY NONCE_KEY AUTH_SALT SECURE_AUTH_SALT LOGGED_IN_SALT NONCE_SALT '
RE_SEP='^["'"'"']?[]]?[[:space:]]*(=>|=|:|,)[[:space:]]*'
RE_WORDCHAR='[A-Za-z0-9_]'
RE_UNQUOTED='^[^[:space:]"'"'"',;#]+'
RE_LICENCE_KEY='licen[cs]e[_-]?(key|code|token|id)$|licen[cs]e[_-]?(key|code|token)[_-]'
RE_CONSTANT='^[A-Z0-9_]+$'

# Prefilter (case-insensitive): a superset of every class above.
COMBINED="$RE_CLOUD|$RE_PUBLIC|BEGIN [A-Z0-9 ]*PRIVATE KEY|://[^/:@[:space:]]+:[^/@[:space:]]+@|pass|pwd|secret|token|api_?key|licen[cs]e|(auth|logged_in|nonce)_(key|salt)"

CLASSES="cloud-token signing-key database-login wp-salt login-in-url licence-key hardcoded-credential public-id"

# --- Matching ----------------------------------------------------------------

TSV_ROWS=""
row() {
  # mode, class, location, key, masked
  local k="${4//$'\t'/ }" m="${5//$'\t'/ }"
  TSV_ROWS="${TSV_ROWS}$1"$'\t'"$2"$'\t'"$3"$'\t'"${k:--}"$'\t'"${m:--}"$'\n'
}

# Keeps the first 4 characters and appends "…". A value shorter than 8
# characters keeps only half of its length, so a mask never reveals more than
# half of any value.
mask() {
  local v="$1" n=4
  [ "${#v}" -lt 8 ] && n=$(( ${#v} / 2 ))
  printf '%s…' "${v:0:$n}"
}

# Name of the identifier that is assigned just before position $2 of line $1.
key_before() {
  local prefix="${1:0:$2}"
  local re='([A-Za-z_][A-Za-z0-9_.-]*)["'"'"']?[]]?[[:space:]]*(=>|=|:|,)[[:space:]]*["'"'"']?$'
  if [[ $prefix =~ $re ]]; then
    printf '%s' "${BASH_REMATCH[1]}"
  fi
}

# Values that only stand in for a secret: empty, sample placeholders, and
# references to environment or template variables.
is_placeholder() {
  local v="$1" r=1
  shopt -s nocasematch
  case "$v" in
    ''|'put your unique phrase here'|*_here|'<'*'>'|'$'*|'{$'*|'${'*|'{{'*|'%'*'%'|getenv*|env\(*|'***'*|xxx*|your[_-]*|'null'|'false'|'true')
      r=0 ;;
  esac
  shopt -u nocasematch
  return "$r"
}

# Reads the value that follows a key. Sets VALUE and returns 0 when a literal
# value follows. An unquoted value counts only when the key starts the line,
# as in .env and YAML files.
VALUE=""
value_after() {
  local line="$1" rest="$2" key="$3" v
  VALUE=""
  [[ $rest =~ $RE_SEP ]] || return 1
  rest="${rest:${#BASH_REMATCH[0]}}"
  case "$rest" in
    "'"*) v="${rest#\'}"; [[ $v == *"'"* ]] || return 1; v="${v%%\'*}" ;;
    '"'*) v="${rest#\"}"; [[ $v == *'"'* ]] || return 1; v="${v%%\"*}" ;;
    *)
      local start='^[[:space:]]*(export[[:space:]]+)?["'"'"']?'"$key"
      [[ $line =~ $start ]] || return 1
      [[ $rest =~ $RE_UNQUOTED ]] || return 1
      v="${BASH_REMATCH[0]}" ;;
  esac
  VALUE="$v"
  return 0
}

# Finds assignment-class keys on a line. $1 line, $2 key regex, $3 case flag
# (i = ignore case), $4 filter function name. Sets FOUND_KEY and FOUND_VALUE.
FOUND_KEY=""
FOUND_VALUE=""
find_assignment() {
  local line="$1" re="$2" ci="$3" filter="$4" s="$1" key rest
  FOUND_KEY=""
  FOUND_VALUE=""
  while :; do
    [ "$ci" = "i" ] && shopt -s nocasematch
    if ! [[ $s =~ $re ]]; then
      shopt -u nocasematch
      return 1
    fi
    shopt -u nocasematch
    key="${BASH_REMATCH[0]}"
    [ -z "$key" ] && return 1
    rest="${s#*"$key"}"
    if "$filter" "$key" && value_after "$line" "$rest" "$key" && "$filter" "$key" "$VALUE"; then
      FOUND_KEY="$key"
      FOUND_VALUE="$VALUE"
      return 0
    fi
    s="$rest"
  done
}

# Filters: called with the key, then with the key and the value.
filter_db() {
  [ "$#" -eq 1 ] && return 0
  ! is_placeholder "$2"
}
filter_salt() {
  case "$SALT_NAMES" in *" $1 "*) ;; *) return 1 ;; esac
  [ "$#" -eq 1 ] && return 0
  ! is_placeholder "$2"
}
filter_licence() {
  local k="$1" ok=1
  shopt -s nocasematch
  [[ $k =~ $RE_LICENCE_KEY ]] && ok=0
  shopt -u nocasematch
  [[ $k =~ $RE_CONSTANT &&$k == *_* && $k != LICEN[CS]E_UR[IL] ]] && ok=0
  [ "$ok" -eq 0 ] || return 1
  [ "$#" -eq 1 ] && return 0
  [ "${#2}" -ge 8 ] || return 1
  case "$2" in http://*|https://*|*' '*) return 1 ;; esac
  ! is_placeholder "$2"
}
filter_generic() {
  [ "$#" -eq 1 ] && return 0
  [ "${#2}" -ge 8 ] || return 1
  case "$2" in *' '*) return 1 ;; esac
  ! is_placeholder "$2"
}

# Reports every class found on one line. $1 mode, $2 location, $3 line.
# A line over 2000 characters (minified code) is cut into overlapping
# 1000-character windows, and only windows that pass the prefilter are
# classified, because the bash matching below is slow on very long lines.
classify() {
  local mode="$1" loc="$2" line="$3" win
  if [ "${#line}" -le 2000 ]; then
    classify_line "$mode" "$loc" "$line"
    return
  fi
  while IFS= read -r -d '' win; do
    classify_line "$mode" "$loc" "$win"
  done < <(printf '%s' "$line" | python3 -I -c '
import re, sys
rx = re.compile(sys.argv[1].replace("[[:space:]]", r"\s"), re.I)
text = sys.stdin.read()
for pos in range(0, len(text), 800):
    win = text[pos:pos + 1000]
    if rx.search(win):
        sys.stdout.write(win + "\0")
' "$COMBINED")
}

classify_line() {
  local mode="$1" loc="$2" line="$3" s pre v key strong=0

  # Token classes. The character before the match must not be a word
  # character, so a key inside a longer identifier does not count.
  local cls re
  for cls in cloud-token public-id; do
    if [ "$cls" = "cloud-token" ]; then re="$RE_CLOUD"; else re="$RE_PUBLIC"; fi
    s="$line"
    while [[ $s =~ $re ]]; do
      v="${BASH_REMATCH[0]}"
      pre="${s%%"$v"*}"
      if [ -z "$pre" ] || ! [[ ${pre: -1} =~ $RE_WORDCHAR ]]; then
        local off=$(( ${#line} - ${#s} + ${#pre} ))
        row "$mode" "$cls" "$loc" "$(key_before "$line" "$off")" "$(mask "$v")"
        strong=1
        break
      fi
      s="${s:$(( ${#pre} + 1 ))}"
    done
  done

  if [[ $line =~ $RE_PRIVKEY ]]; then
    v="${BASH_REMATCH[0]#-----BEGIN }"
    row "$mode" signing-key "$loc" "${v%-----}" ""
  fi

  if [[ $line =~ $RE_URL ]]; then
    local whole="${BASH_REMATCH[0]}" lead="${BASH_REMATCH[1]}"
    local scheme="${BASH_REMATCH[2]}" pass="${BASH_REMATCH[4]}"
    if ! is_placeholder "$pass"; then
      shopt -s nocasematch
      if [[ $scheme =~ $RE_DB_SCHEMES ]]; then cls=database-login; else cls=login-in-url; fi
      shopt -u nocasematch
      local uoff="${line%%"$whole"*}"
      row "$mode" "$cls" "$loc" "$(key_before "$line" "$(( ${#uoff} + ${#lead} ))")" "$(mask "$pass")"
      strong=1
    fi
  fi

  if find_assignment "$line" "$RE_KEY_DB" i filter_db; then
    row "$mode" database-login "$loc" "$FOUND_KEY" "$(mask "$FOUND_VALUE")"
    strong=1
  fi
  if find_assignment "$line" "$RE_KEY_SALT" c filter_salt; then
    row "$mode" wp-salt "$loc" "$FOUND_KEY" "$(mask "$FOUND_VALUE")"
    strong=1
  fi
  if find_assignment "$line" "$RE_KEY_LICENCE" i filter_licence; then
    row "$mode" licence-key "$loc" "$FOUND_KEY" "$(mask "$FOUND_VALUE")"
    strong=1
  fi
  if [ "$strong" -eq 0 ] && find_assignment "$line" "$RE_KEY_GENERIC" i filter_generic; then
    row "$mode" hardcoded-credential "$loc" "$FOUND_KEY" "$(mask "$FOUND_VALUE")"
  fi
}

# --- File lists --------------------------------------------------------------

# File names (matched against the base name) that usually hold credentials.
SENSITIVE_NAMES=(
  # keys and certificates
  'id_rsa*' '*.key' '*.pem' '*.p12' '*.pfx' '*.kdbx'
  # environment and config
  '.env' '.env.?*' 'wp-config.php' 'credentials.json' '.htpasswd'
  # package-manager credentials
  '.npmrc' 'auth.json'
  # dumps and backups
  '*.dump' '*.sql' '*.sql.gz' '*.bak'
)
is_sensitive_name() {
  local base="${1##*/}" pat
  for pat in "${SENSITIVE_NAMES[@]}"; do
    # shellcheck disable=SC2053
    [[ $base == $pat ]] && return 0
  done
  return 1
}
EXCLUDE_RE='(^|/)(vendor|node_modules|\.git)/'

# Prints the target's file list, NUL-separated, relative to the target.
list_files() {
  if [ "$IS_GIT" -eq 1 ]; then
    git -C "$TARGET" -c core.fsmonitor=false ls-files -z -- . \
      ':(exclude,glob)**/vendor/**' ':(exclude,glob)**/node_modules/**'
  else
    (cd "$TARGET" && find . \( -name vendor -o -name node_modules -o -name .git \) -prune \
      -o -type f -print0) | while IFS= read -r -d '' f; do printf '%s\0' "${f#./}"; done
  fi
}

# --- Tree scan ---------------------------------------------------------------

TRACKED_SENSITIVE=""
if [ "$WANT_TREE" -eq 1 ] || [ "$WANT_HISTORY" -eq 1 ]; then
  while IFS= read -r -d '' f; do
    if is_sensitive_name "$f" && ! [[ $f =~ $EXCLUDE_RE ]]; then
      TRACKED_SENSITIVE="${TRACKED_SENSITIVE}${f}"$'\n'
    fi
  done < <(list_files)
fi

if [ "$WANT_TREE" -eq 1 ]; then
  while IFS= read -r -d '' file && IFS= read -r rest; do
    lineno="${rest%%:*}"
    content="${rest#*:}"
    classify tree "$file:$lineno" "$content"
  done < <(cd "$TARGET" && list_files | xargs -0 grep --null -HnIE -i -e "$COMBINED" /dev/null 2>/dev/null)
fi

# --- History scan ------------------------------------------------------------

HISTORY_SENSITIVE=""
if [ "$WANT_HISTORY" -eq 1 ]; then
  if [ -n "$RANGE" ]; then
    REVS=("$RANGE")
  else
    REVS=(--all)
  fi

  # One `git log -p` pass is read by a Python filter. Identical candidate
  # lines recur across commits, so the filter groups them: it prints one "L"
  # record per distinct line (line only), then one "P" record per place that
  # line appears (commit, file). The shell classifies each distinct line once
  # and copies its rows to every place. It also prints a record per sensitive
  # file added by a commit ("A", commit, path). Fields are separated by U+001F.
  LOC_MARK=$'\036'
  HIST_ROWS=""
  while IFS=$'\037' read -r kind c f content; do
    case "$kind" in
      L)
        saved_rows="$TSV_ROWS"
        TSV_ROWS=""
        classify history "$LOC_MARK" "$c"
        HIST_ROWS="$TSV_ROWS"
        TSV_ROWS="$saved_rows" ;;
      P)
        [ -n "$HIST_ROWS" ] && TSV_ROWS="${TSV_ROWS}${HIST_ROWS//"$LOC_MARK"/$c:$f}" ;;
      A)
        case $'\n'"$TRACKED_SENSITIVE" in *$'\n'"$f"$'\n'*) continue ;; esac
        case $'\n'"$HISTORY_SENSITIVE" in *$'\n'"$f"$'\t'*) continue ;; esac
        HISTORY_SENSITIVE="${HISTORY_SENSITIVE}${f}"$'\t'"${c}"$'\n' ;;
    esac
  done < <(SENSITIVE_LIST="$(printf '%s\n' "${SENSITIVE_NAMES[@]}")" \
             python3 -I - "$TARGET" "$COMBINED" "$EXCLUDE_RE" "${REVS[@]}" <<'PY'
import fnmatch, os, re, subprocess, sys

target, combined, exclude = sys.argv[1:4]
revs = sys.argv[4:]
hit_rx = re.compile(combined.replace("[[:space:]]", r"\s"), re.I)
skip_rx = re.compile(exclude)
names = [n for n in os.environ.get("SENSITIVE_LIST", "").split("\n") if n]
SEP = "\x1f"


def sensitive(path):
    base = path.rsplit("/", 1)[-1]
    return any(fnmatch.fnmatchcase(base, pat) for pat in names)


def header_path(line):
    rest = line[len("diff --git "):]
    size = (len(rest) - 5) // 2
    if size > 0 and rest.startswith("a/") and rest[2 + size:] == " b/" + rest[2:2 + size]:
        return rest[2:2 + size]
    return None


cmd = ["git", "-C", target, "-c", "core.quotepath=off", "-c", "core.fsmonitor=false",
       "log"] + revs + ["-p", "--format=commit %h", "--no-color", "--no-ext-diff",
                        "--no-textconv", "--no-renames"]
proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
commit, path, in_header = "", None, False
places = {}
skip_binary = False
for raw in proc.stdout:
    if raw[:1] not in b"+-" and not in_header and not raw.startswith((b"commit ", b"diff --git ")):
        continue
    line = raw.decode("utf-8", "replace").rstrip("\n")
    if in_header:
        if line.startswith("@@"):
            in_header = False
        elif line.startswith("new file mode") and path and not skip_rx.search(path) and sensitive(path):
            sys.stdout.write("A%s%s%s%s\n" % (SEP, commit, SEP, path))
        elif line.startswith("--- a/"):
            path = line[6:]
        elif line.startswith("+++ b/"):
            path = line[6:]
        continue
    if line.startswith("commit "):
        commit = line[7:]
    elif line.startswith("diff --git "):
        in_header = True
        path = header_path(line)
    elif line[:1] in ("+", "-") and path and hit_rx.search(line[1:]) and not skip_rx.search(path):
        places.setdefault(line[1:], set()).add((commit, path))
proc.wait()
out = sys.stdout
for content, where in places.items():
    out.write("L%s%s\n" % (SEP, content))
    for c, f in sorted(where):
        out.write("P%s%s%s%s\n" % (SEP, c, SEP, f))
PY
          )
fi

# --- Output ------------------------------------------------------------------

TSV="$OUT/secrets.tsv"
{
  printf 'mode\tclass\tlocation\tkey\tmasked\n'
  printf '%s' "$TSV_ROWS" | sort -u
} > "$TSV"

SF="$OUT/sensitive-files.txt"
{
  printf 'status\tpath\tadded_in\n'
  if [ "$WANT_TREE" -eq 1 ] || [ "$IS_GIT" -eq 1 ]; then
    printf '%s' "$TRACKED_SENSITIVE" | sed '/^$/d' | sort -u | awk '{ print "tracked\t" $0 "\t-" }'
  fi
  printf '%s' "$HISTORY_SENSITIVE" | sed '/^$/d' | sort -u | awk '{ print "history-only\t" $0 }'
} > "$SF"

if command -v gitleaks >/dev/null 2>&1; then
  GL=(gitleaks detect --source "$TARGET" --report-format json --report-path "$OUT/gitleaks-redacted.json" --redact --exit-code 0)
  if [ "$IS_GIT" -eq 0 ] || [ "$WANT_HISTORY" -eq 0 ]; then
    GL+=(--no-git)
  elif [ -n "$RANGE" ]; then
    GL+=("--log-opts=$RANGE")
  fi
  if "${GL[@]}" >/dev/null 2>&1; then
    note "gitleaks ran with --redact: $OUT/gitleaks-redacted.json (candidates; mask before quoting)."
  else
    note "gitleaks failed; its output is not used."
  fi
else
  note "gitleaks not installed; only the built-in patterns ran."
fi

modes=""
[ "$WANT_TREE" -eq 1 ] && modes="tree"
[ "$WANT_HISTORY" -eq 1 ] && modes="${modes:+$modes+}history${RANGE:+ ($RANGE)}"
echo "find-secrets: $TARGET"
echo "modes: ${modes:-none}"
for cls in $CLASSES; do
  t=$(awk -F'\t' -v c="$cls" 'NR > 1 && $1 == "tree" && $2 == c' "$TSV" | wc -l | tr -d ' ')
  h=$(awk -F'\t' -v c="$cls" 'NR > 1 && $1 == "history" && $2 == c' "$TSV" | wc -l | tr -d ' ')
  printf '%-20s tree=%s history=%s\n' "$cls" "$t" "$h"
done
st=$(awk -F'\t' 'NR > 1 && $1 == "tracked"' "$SF" | wc -l | tr -d ' ')
sh=$(awk -F'\t' 'NR > 1 && $1 == "history-only"' "$SF" | wc -l | tr -d ' ')
printf '%-20s tracked=%s history-only=%s\n' "sensitive-files" "$st" "$sh"
printf '%s' "$NOTES"
echo "wrote: $TSV"
echo "wrote: $SF"
exit 0
