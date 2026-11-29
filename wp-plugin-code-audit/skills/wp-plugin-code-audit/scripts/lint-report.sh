#!/usr/bin/env bash
# Checks a written audit report against the report rules in
# references/shared-conventions.md and the report templates.
#
# Usage: bash lint-report.sh <report.md> [--type plugin|theme|project]
#
# The report type comes from the title line, then from the file name.
# Prints one line per problem: "ERROR <line>: ..." or "WARN <line>: ...".
# Exit status: 0 = no errors (warnings allowed), 1 = errors, 2 = usage error.
# Read-only: the script reads the report and writes nothing.

set -euo pipefail

if [ "$#" -lt 1 ] || [ "$1" = "-h" ] || [ "$1" = "--help" ]; then
  awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"
  exit 2
fi

REPORT="$1"
shift
TYPE=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --type)
      if [ "$#" -lt 2 ]; then
        echo "$1 needs a value" >&2
        exit 2
      fi
      TYPE="$2"
      shift 2
      ;;
    *) echo "Unknown argument: $1" >&2; exit 2 ;;
  esac
done

if [ ! -f "$REPORT" ]; then
  echo "Report not found: $REPORT" >&2
  exit 2
fi

if ! command -v python3 >/dev/null 2>&1; then
  echo "python3 is required" >&2
  exit 2
fi

exec python3 -I - "$REPORT" "$TYPE" <<'PY'
import os
import re
import sys

path, forced_type = sys.argv[1], sys.argv[2]
with open(path, encoding="utf-8") as fh:
    lines = fh.read().split("\n")

errors = []
warnings = []


def err(n, msg):
    errors.append((n, msg))


def warn(n, msg):
    warnings.append((n, msg))


# --- Report type -----------------------------------------------------------

title = next((l for l in lines if l.startswith("# ")), "")
name = os.path.basename(path)
rtype = forced_type
if not rtype:
    if title.startswith("# Project security audit"):
        rtype = "project"
    elif title.startswith("# Theme audit"):
        rtype = "theme"
    elif title.startswith("# Audit"):
        rtype = "plugin"
    elif name.startswith("PROJECT-SECURITY-AUDIT"):
        rtype = "project"
    elif name.startswith("THEME-AUDIT"):
        rtype = "theme"
    elif name.startswith("AUDIT"):
        rtype = "plugin"
if rtype not in ("plugin", "theme", "project"):
    print("Cannot tell the report type; pass --type plugin|theme|project", file=sys.stderr)
    sys.exit(2)

# --- Code blocks: rules about prose skip them ------------------------------

in_code = [False] * len(lines)
fence = None
for i, l in enumerate(lines):
    m = re.match(r"^\s*(`{3,}|~{3,})", l)
    if fence is None and m:
        fence = m.group(1)
        in_code[i] = True
    elif fence is not None:
        in_code[i] = True
        if l.strip().startswith(fence):
            fence = None


def prose(i):
    """Line i without inline code, or '' inside a fenced block."""
    if in_code[i]:
        return ""
    return re.sub(r"`[^`]*`", "", lines[i])


# --- Sections --------------------------------------------------------------

sections = []  # (line index, heading text)
for i, l in enumerate(lines):
    if not in_code[i] and l.startswith("## "):
        sections.append((i, l[3:].strip()))


def section_range(prefix):
    for k, (i, h) in enumerate(sections):
        if h.startswith(prefix):
            end = sections[k + 1][0] if k + 1 < len(sections) else len(lines)
            return i, end
    return None


def structural_checks():
    """Run the report-shape rules and return the parsed findings."""
    REQUIRED = {
        "plugin": ["TL;DR", "Summary", "Scope", "Findings", "Verified false",
                   "Recommendation", "Sources", "Tooling output", "Audit metadata"],
        "project": ["TL;DR", "Summary", "General / codebase", "Plugins", "Themes",
                    "Recommendation", "Appendix A: Component inventory",
                    "Appendix B: Checked and clean", "Appendix C: Verified false",
                    "Appendix D: Open questions for production", "Appendix E: Sources",
                    "Appendix F: Method"],
    }
    REQUIRED["theme"] = REQUIRED["plugin"]

    positions = []
    for req in REQUIRED[rtype]:
        found = [i for i, h in sections if h.startswith(req)]
        if not found:
            err(0, f"missing section '## {req}'")
        else:
            positions.append((found[0], req))
    for (a, ra), (b, rb) in zip(positions, positions[1:]):
        if b < a:
            err(b + 1, f"section '## {rb}' comes before '## {ra}'; keep the template order")
    if sections and not sections[0][1].startswith("TL;DR"):
        err(sections[0][0] + 1, "the first section must be '## TL;DR'")

    # --- Findings --------------------------------------------------------------

    SEV = {"C": "CRITICAL", "H": "HIGH", "M": "MEDIUM", "L": "LOW", "I": "INFO"}
    EMOJI = {"CRITICAL": "🔴", "HIGH": "🟠", "MEDIUM": "🟡", "LOW": "🟢", "INFO": "⚪"}
    WORD = {"CRITICAL": "critical", "HIGH": "high", "MEDIUM": "medium", "LOW": "low", "INFO": "info"}
    ID_RE = r"(?:(?:G|[PT]-[a-z0-9][a-z0-9-]*)-)?[CHMLI][0-9]+"
    HEAD_RE = re.compile(
        r"^#{3,4}\s+(\S+)\s+(CRITICAL|HIGH|MEDIUM|LOW|INFO)\s+[—–-]\s+(" + ID_RE + r"):\s*(.*)$")

    findings = []  # dicts
    for i, l in enumerate(lines):
        if in_code[i]:
            continue
        m = HEAD_RE.match(l)
        if not m:
            continue
        emoji, sev, fid, rest = m.groups()
        end = len(lines)
        for j in range(i + 1, len(lines)):
            if not in_code[j] and lines[j].startswith("#"):
                end = j
                break
        letter = re.search(r"([CHMLI])[0-9]+$", fid).group(1)
        is_decision = rest.rstrip().endswith("[DECISION]")
        title_text = re.sub(r"\s*\[DECISION\]\s*$", "", rest).strip()
        title_text = title_text.split(" — ")[-1].strip()
        findings.append(dict(line=i, end=end, sev=sev, id=fid, emoji=emoji,
                             decision=is_decision, title=title_text))
        if SEV[letter] != sev:
            err(i + 1, f"{fid} is in the {SEV[letter].lower()} numbering but the heading says {sev}")
        if EMOJI[sev] != emoji:
            err(i + 1, f"{fid}: {sev} headings use {EMOJI[sev]}, not {emoji}")

    seen = {}
    for f in findings:
        if f["id"] in seen:
            err(f["line"] + 1, f"{f['id']} has a second heading (first at line {seen[f['id']] + 1}); count each finding once")
        else:
            seen[f["id"]] = f["line"]

    if not findings:
        warn(0, "no finding headings found (format: ### 🟠 HIGH — H1: ...)")

    GOOD_LABELS = ["independently re-checked in source"]
    if rtype == "project":
        GOOD_LABELS += ["confirmed on production files", "advisory and version match",
                        "owner's production check", "observed on the live site"]

    for f in findings:
        block = lines[f["line"] + 1:f["end"]]
        text = "\n".join(block).lower()
        has_verified = any(re.match(r"^\*\*(verified|evidence)\b", b.strip().lower()) for b in block)
        if not has_verified and f["sev"] in ("CRITICAL", "HIGH"):
            err(f["line"] + 1, f"{f['id']} has no 'Verified.' or 'Evidence.' line")
        elif not has_verified and f["sev"] == "MEDIUM":
            warn(f["line"] + 1, f"{f['id']} has no 'Verified.' line")
        if f["sev"] in ("CRITICAL", "HIGH") and not any(lbl in text for lbl in GOOD_LABELS):
            err(f["line"] + 1, f"{f['id']} is {f['sev'].lower()} but its evidence does not say "
                "'independently re-checked in source'; re-check it in source first")
        if f["decision"]:
            callout = [b for b in block if b.strip().startswith("> **[DECISION]")]
            if not callout:
                err(f["line"] + 1, f"{f['id']} is marked [DECISION] but has no '> **[DECISION]' callout")
            elif "default if unanswered" not in " ".join(callout).lower():
                err(f["line"] + 1, f"{f['id']}: the [DECISION] callout does not state 'Default if unanswered'")

    counts = {s: 0 for s in SEV.values()}
    for fid, first in seen.items():
        counts[next(f["sev"] for f in findings if f["line"] == first)] += 1
    total = sum(counts.values())

    # --- Summary block: Verdict, Counts, At a glance, Top 3, Decisions --------


    def find_line(pattern):
        rx = re.compile(pattern)
        for i, l in enumerate(lines):
            if not in_code[i] and rx.search(l):
                return i
        return None


    def parse_counts(text):
        got = {}
        for sev, word in WORD.items():
            m = re.search(r"(\d+)\s+" + word + r"\b", text)
            if m:
                got[sev] = int(m.group(1))
        return got


    ci = find_line(r"^\*\*Counts:\*\*")
    if ci is None:
        err(0, "missing '**Counts:**' line")
    else:
        got = parse_counts(lines[ci])
        for sev in SEV.values():
            if sev not in got:
                err(ci + 1, f"Counts line has no {WORD[sev]} count")
            elif got[sev] != counts[sev]:
                err(ci + 1, f"Counts says {got[sev]} {WORD[sev]}, the report has {counts[sev]} {WORD[sev]} finding headings")

    gi = find_line(r"^\*\*At a glance:\*\*")
    if gi is None:
        err(0, "missing '**At a glance:**' line in the TL;DR")
    else:
        got = parse_counts(lines[gi])
        for sev in SEV.values():
            if sev in got and got[sev] != counts[sev]:
                err(gi + 1, f"At a glance says {got[sev]} {WORD[sev]}, the report has {counts[sev]}")

    if rtype == "project":
        ai = find_line(r"^\*\*By area:\*\*")
        if ai is None:
            err(0, "missing '**By area:**' line")
        else:
            m = re.search(r"General\s+(\d+).*?Plugins\s+(\d+).*?Themes\s+(\d+)", lines[ai])
            if not m:
                err(ai + 1, "By area line must give General, Plugins and Themes counts")
            elif sum(int(x) for x in m.groups()) != total:
                err(ai + 1, f"By area adds up to {sum(int(x) for x in m.groups())}, the report has {total} findings")

    ti = find_line(r"^\*\*Top 3 to fix first:\*\*")
    if ti is None:
        err(0, "missing '**Top 3 to fix first:**' list")
    else:
        items = 0
        for l in lines[ti + 1:]:
            if re.match(r"^\s*\d+\.\s", l):
                items += 1
            else:
                break
        if items != 3:
            err(ti + 1, f"Top 3 to fix first has {items} items; it must have exactly three")

    decision_ids = {f["id"] for f in findings if f["decision"]}
    di = find_line(r"^\*\*Decisions needed from the owner:\*\*")
    if decision_ids:
        if di is None:
            err(0, f"{len(decision_ids)} [DECISION] findings but no '**Decisions needed from the owner:**' line")
        else:
            m = re.search(r":\*\*\s*(\d+)", lines[di])
            if not m or int(m.group(1)) != len(decision_ids):
                err(di + 1, f"Decisions line must say {len(decision_ids)}")
    elif di is not None:
        err(di + 1, "Decisions line present but no finding is marked [DECISION]; omit the line")

    dr = section_range("Decisions needed from the owner")
    if decision_ids and dr is None:
        err(0, "missing section '## Decisions needed from the owner'")
    if dr and not decision_ids:
        err(dr[0] + 1, "Decisions section present but no finding is marked [DECISION]; omit it")
    if dr:
        table_ids = set()
        for i in range(dr[0], dr[1]):
            if lines[i].startswith("|"):
                cell = lines[i].split("|")[1].strip().strip("*`").strip()
                if re.fullmatch(ID_RE, cell):
                    table_ids.add(cell)
        for x in sorted(decision_ids - table_ids):
            err(dr[0] + 1, f"{x} is marked [DECISION] but is missing from the Decisions table")
        for x in sorted(table_ids - decision_ids):
            err(dr[0] + 1, f"{x} is in the Decisions table but its heading is not marked [DECISION]")
        rec = section_range("Recommendation")
        if rec and rec[0] < dr[0]:
            err(dr[0] + 1, "the Decisions section must come right before '## Recommendation'")

    vi = find_line(r"^\*\*Verdict[^*]*:\*\*")
    verdict = None
    if vi is None:
        err(0, "missing '**Verdict:**' line")
    else:
        m = re.search(r":\*\*\s*(GO WITH FIXES|NO-GO|GO)\b", lines[vi])
        if not m:
            err(vi + 1, "Verdict must be GO, NO-GO or GO WITH FIXES")
        else:
            verdict = m.group(1)

    if verdict:
        live = [f for f in findings if not f["decision"] and seen[f["id"]] == f["line"]]
        c = sum(f["sev"] == "CRITICAL" for f in live)
        h = sum(f["sev"] == "HIGH" for f in live)
        m_ = sum(f["sev"] == "MEDIUM" for f in live)
        lo = sum(f["sev"] == "LOW" for f in live)
        if c or h >= 3:
            expected = {"NO-GO"}
        elif h:
            expected = {"GO WITH FIXES", "NO-GO"}
        elif m_ and m_ + lo > 5:
            expected = {"GO WITH FIXES"}
        else:
            expected = {"GO"}
        if verdict not in expected:
            warn(vi + 1, f"Verdict {verdict} does not match the Verdict Rules for {c} critical, {h} high, "
                 f"{m_} medium, {lo} low (expected {' or '.join(sorted(expected))}); explain it in the "
                 "reasoning if a finding does not apply to the deployed configuration")

    # --- Summary findings table ------------------------------------------------

    sr = section_range("Summary")
    if sr:
        rows = {}
        prio_col = None
        for i in range(sr[0], sr[1]):
            l = lines[i]
            if in_code[i] or not l.startswith("|"):
                continue
            cells = [c.strip() for c in l.strip().strip("|").split("|")]
            names = [c.lower() for c in cells]
            if "finding" in names or "id" in names:
                prio_col = next((k for k, c in enumerate(names) if c in ("priority", "severity")), None)
                continue
            first = cells[0].replace("`", "").strip()
            fid = first.split(" · ")[0].strip()
            if not re.fullmatch(ID_RE, fid):
                continue
            if fid in rows:
                err(i + 1, f"{fid} appears twice in the Summary table")
            prio = cells[prio_col] if prio_col is not None and prio_col < len(cells) else ""
            rows[fid] = (i, first.split(" · ", 1)[1].strip() if " · " in first else "", prio)
        heading_ids = {f["id"] for f in findings}
        for x in sorted(heading_ids - set(rows)):
            err(sr[0] + 1, f"{x} has a heading but no row in the Summary table")
        for x in sorted(set(rows) - heading_ids):
            err(rows[x][0] + 1, f"{x} is in the Summary table but has no finding heading")

        def norm(s):
            return re.sub(r"[^a-z0-9]+", " ", s.lower()).strip()

        by_id = {f["id"]: f for f in findings}
        for fid, (i, ttl, prio) in rows.items():
            f = by_id.get(fid)
            if not f:
                continue
            if prio and WORD[f["sev"]] not in norm(prio).split():
                err(i + 1, f"{fid}: Summary priority '{prio}' does not match the heading severity {f['sev']}")
            if ttl and norm(ttl) != norm(f["title"]):
                warn(i + 1, f"{fid}: Summary title differs from the heading title")
        rank = {"CRITICAL": 0, "HIGH": 1, "MEDIUM": 2, "LOW": 3, "INFO": 4}
        by_line = sorted(((rows[f["id"]][0], rank[f["sev"]]) for f in findings if f["id"] in rows))
        if [r for _, r in by_line] != sorted(r for _, r in by_line):
            warn(sr[0] + 1, "Summary table is not in severity order")

    # --- TL;DR -----------------------------------------------------------------

    tr = section_range("TL;DR")
    if tr:
        end = vi if vi is not None and tr[0] < vi < tr[1] else tr[1]
        if gi is not None and tr[0] < gi < end:
            end = gi + 1
        TOOLS = r"\b(PHPCS|WPCS|PHPStan|Plugin Check|Theme Check|composer|npm|WPVulnerability|Wordfence|" \
                r"Patchstack|OSV|semgrep|gitleaks|grep|WP-CLI|wp-cli|subagent|script)\b"
        for i in range(tr[0] + 1, end):
            l = lines[i]
            if in_code[i] or l.startswith("(Contract") or l.startswith("site path"):
                continue
            if "`" in l:
                err(i + 1, "TL;DR holds a code identifier; describe it in plain words")
            p = prose(i)
            if re.search(r"\b" + ID_RE + r"\b", p) and not l.startswith("**At a glance"):
                err(i + 1, "TL;DR holds a finding ID; the TL;DR has no IDs")
            if re.search(r"\b[\w./-]+\.(php|js|json|css|html|txt|sh|env|lock|yml|yaml)\b", p):
                err(i + 1, "TL;DR holds a file name; only a site path such as /legacy/ is allowed")
            if re.search(TOOLS, p, re.I):
                err(i + 1, "TL;DR names a tool or process; describe what was checked in plain words")
            if len(p.split()) > 45 and p.lstrip().startswith(("-", "*", "1", "2", "3", "4", "5")):
                warn(i + 1, "TL;DR item over 45 words; shorten it")

        def count_items(label, rx):
            li = None
            for i in range(tr[0], end):
                if lines[i].startswith(label):
                    li = i
                    break
            if li is None:
                err(tr[0] + 1, f"TL;DR has no '{label}' part")
                return None
            n = 0
            for l in lines[li + 1:end]:
                if re.match(rx, l):
                    n += 1
                elif l.strip() == "":
                    if n:
                        break
                else:
                    break
            return li, n

        for label, rx, lo_, hi_ in (("**What needs attention now**", r"^\s*[-*]\s", 1, 5),
                                    ("**What is in good shape**", r"^\s*[-*]\s", 2, 3),
                                    ("**Recommended next steps**", r"^\s*\d+\.\s", 3, 5)):
            r = count_items(label, rx)
            if r and not (lo_ <= r[1] <= hi_):
                warn(r[0] + 1, f"'{label.strip('*')}' has {r[1]} items; the contract asks for {lo_} to {hi_}")
        if not any(lines[i].startswith("**Overall:**") for i in range(tr[0], end)):
            err(tr[0] + 1, "TL;DR has no '**Overall:**' sentence")

    # --- Whole report ----------------------------------------------------------

    NAMES = re.compile(r"\b(wp-plugin-code-audit|wp-theme-code-audit|wp-project-security-audit|"
                       r"wp-plugin-audit-remediation|wp-pr-review|wp-mnemon|inventory\.sh|dep-audit\.sh|"
                       r"vuln-lookup\.sh|bundled-libs\.sh|prod-check\.sh|live-check\.sh|lint-report\.sh|"
                       r"candidates\.tsv|coverage\.py)\b")
    PROCESS = re.compile(r"\b(orchestrator|sub-?agents?|section files?|model tiers?|single-model run|"
                         r"phase\s+\d+[a-z]?)\b", re.I)
    SECRETS = re.compile(r"(AKIA[0-9A-Z]{16}|ASIA[0-9A-Z]{16}|AIza[0-9A-Za-z_-]{35}|xox[baprs]-[0-9A-Za-z-]{10,}|"
                         r"gh[pousr]_[0-9A-Za-z]{20,}|glpat-[0-9A-Za-z_-]{20,}|[sr]k_live_[0-9A-Za-z]{10,}|"
                         r"-----BEGIN [A-Z ]*PRIVATE KEY-----|https?://[^/\s:@]+:[^@\s/]+@)")
    EMAIL = re.compile(r"\b[\w.+-]+@[\w-]+(\.[\w-]+)+\b")
    PLACEHOLDER = re.compile(r"<([A-Za-z][^<>\n]{0,60})>")
    HTML = {"a", "br", "details", "summary", "sup", "sub", "kbd", "code", "em", "strong", "p", "ul",
            "ol", "li", "img", "script", "iframe", "style", "div", "span", "b", "i", "hr", "table"}
    FILLER = re.compile(r"\b(very|simply|just|basically|in order to|leverag(e|es|ed|ing)|utiliz(e|es|ed|ing))\b", re.I)

    for i, l in enumerate(lines):
        if NAMES.search(l):
            err(i + 1, f"names an audit skill or its script ({NAMES.search(l).group(1)}); describe the method in plain terms")
        if re.search(r"\b(white|black)list(s|ed|ing)?\b", l, re.I):
            err(i + 1, "use allowlist / denylist")
        if SECRETS.search(l):
            err(i + 1, "secret value in clear text: keep only its name, where it is, and its first 4 characters plus …")
        if EMAIL.search(l):
            warn(i + 1, "email address; allowed only for a vendor's published security contact, never a site user")
        p = prose(i)
        if not p:
            continue
        if PROCESS.search(p):
            err(i + 1, f"process word '{PROCESS.search(p).group(1)}'; the report describes the method in plain terms")
        for m in PLACEHOLDER.finditer(p):
            tag = m.group(1).split()[0].strip("/").lower()
            if tag not in HTML:
                err(i + 1, f"unfilled placeholder <{m.group(1)}>")
        if re.search(r"\b(YYYY-MM-DD|yyyy-mm-dd|X\.Y\.Z)\b", p):
            err(i + 1, "unfilled placeholder (date or version)")
        if FILLER.search(p):
            warn(i + 1, f"filler word '{FILLER.search(p).group(1)}'")

    return findings


findings = structural_checks()


# --- Output ----------------------------------------------------------------

for n, msg in sorted(errors):
    print(f"ERROR {n}: {msg}")
for n, msg in sorted(warnings):
    print(f"WARN {n}: {msg}")
print(f"{rtype} report: {len(findings)} findings, {len(errors)} errors, {len(warnings)} warnings")
sys.exit(1 if errors else 0)
PY
