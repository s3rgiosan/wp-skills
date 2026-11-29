#!/usr/bin/env bash
# Runs tool-check.sh with and without a target and checks the output shape:
# exit 0, the three blocks in order, and well-formed rows in each block.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PRE="$HERE/../../skills/wp-plugin-code-audit/scripts/tool-check.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
FAILED=0

check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; FAILED=1; fi; }

# Prints the rows of one block, without its title line.
block() { awk -v b="$2" '$0 == b { on = 1; next } /^[A-Z ]+$/ { on = 0 } on && NF' <<<"$1"; }

mkdir -p "$TMP/acme-plugin"
printf '<?php\n' > "$TMP/acme-plugin/acme-plugin.php"
BEFORE="$(find "$TMP/acme-plugin" | sort)"

for label in no-target target; do
  if [ "$label" = "target" ]; then
    out="$(bash "$PRE" "$TMP/acme-plugin")"; code=$?
  else
    out="$(bash "$PRE")"; code=$?
  fi
  check "$label: exit 0" '[ "$code" -eq 0 ]'
  check "$label: blocks in order" '[ "$(grep -E "^(FOUND|AUDIT STEPS|WOULD HELP)$" <<<"$out" | tr "\n" " ")" = "FOUND AUDIT STEPS WOULD HELP " ]'
  check "$label: FOUND rows are tool=, status=, version= pairs" \
    '! block "$out" FOUND | grep -vqE "^tool=(\"[^\"]+\"|[^ \"]+) status=(found|missing) version=(\"[^\"]+\"|[^ \"]+)$"'
  for t in php python3 git composer npm node phpcs phpcs-wordpress-standard phpstan wp gitleaks docker gh; do
    check "$label: tool $t listed" 'block "$out" FOUND | grep -q "^tool=$t "'
  done
  check "$label: tools probed in the fixed order" '[ "$(block "$out" FOUND | grep -oE "^tool=(git|python3|php|composer|node|npm|wp|phpcs|phpstan|gh|docker|gitleaks) " | sed "s/^tool=//" | tr -d " " | tr "\n" " ")" = "git python3 php composer node npm wp phpcs phpstan gh docker gitleaks " ]'
  check "$label: AUDIT STEPS rows have step, status and detail" '! block "$out" "AUDIT STEPS" | grep -vqE "^step=(\"[^\"]+\"|[^ \"]+) status=[a-z-]+ detail=(\"[^\"]+\"|[^ \"]+)$"'
  for p in "tool scan" "history secrets scan" "runtime inventory" "reproduce" "report checker"; do
    check "$label: step $p listed" 'block "$out" "AUDIT STEPS" | grep -qE "^step=\"?$p\"? "'
  done
  check "$label: no sweep tokenizer step" '! block "$out" "AUDIT STEPS" | grep -q "tokenizer"'
  check "$label: runtime steps ask for an approved site" \
    '[ "$(block "$out" "AUDIT STEPS" | grep -c "needs an approved local site: ask the owner")" -eq 2 ]'
  check "$label: WOULD HELP rows have tool and adds" '! block "$out" "WOULD HELP" | grep -vqE "^tool=(\"[^\"]+\"|[^ \"]+) adds=\"[^\"]+\"$"'
  check "$label: no install commands" '! grep -qiE "(brew|apt(-get)?|npm|composer|pip3?) (install|require)" <<<"$out"'
done

out="$(bash "$PRE" "$TMP/acme-plugin")"
check "non-git target: history scan unavailable" 'grep -q "^step=\"history secrets scan\" status=unavailable " <<<"$out"'
check "target unchanged" '[ "$BEFORE" = "$(find "$TMP/acme-plugin" | sort)" ]'

exit "$FAILED"
