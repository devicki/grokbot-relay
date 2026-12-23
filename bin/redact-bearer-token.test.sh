#!/usr/bin/env bash
# status / start / restart output must not print the --bearer-token value.
# Uses only fake dummy tokens and a fake systemctl; never runs the real service.
#   ./bin/redact-bearer-token.test.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=grokbot-relay
source "$ROOT/bin/grokbot-relay"

fail=0
ok() { echo "ok  $1"; }
bad() { echo "FAIL $1" >&2; fail=1; }

expect_eq() { # desc want got
  if [[ "$2" == "$3" ]]; then ok "$1"; else bad "$1"; printf 'want: %s\ngot:  %s\n' "$2" "$3" >&2; fi
}

r() { redact_bearer <<< "$1"; }

expect_eq "space-separated value" \
  '  `-12 /opt/x/bdk serve --bearer-token [REDACTED] --no-playground' \
  "$(r '  `-12 /opt/x/bdk serve --bearer-token dummy-token-123 --no-playground')"
expect_eq "= value" '--bearer-token=[REDACTED] --no-playground' "$(r '--bearer-token=dummy-token-123 --no-playground')"
expect_eq "double-quoted value with spaces" 'x --bearer-token [REDACTED] y' "$(r 'x --bearer-token "dummy a b" y')"
expect_eq "single-quoted value with spaces" "x --bearer-token=[REDACTED] y" "$(r "x --bearer-token='dummy a b' y")"
expect_eq "= double-quoted value" 'x --bearer-token=[REDACTED] y' "$(r 'x --bearer-token="dummy a=b" y')"
expect_eq "multiple occurrences on one line" \
  '--bearer-token [REDACTED] --bearer-token=[REDACTED]' \
  "$(r '--bearer-token dummy-1 --bearer-token=test-secret')"
expect_eq "value at end of line" 'bdk --bearer-token [REDACTED]' "$(r 'bdk --bearer-token dummy-token-123')"
expect_eq "line without the flag is untouched" '     Active: active (running) since today' "$(r '     Active: active (running) since today')"
expect_eq "flag without a value is untouched" 'bdk --bearer-token' "$(r 'bdk --bearer-token')"
expect_eq "unterminated quote is still masked" 'x --bearer-token [REDACTED]' "$(r 'x --bearer-token "dummy unterminated')"

multi="$(printf '%s\n' 'CGroup: /x' '  `-1 bdk --bearer-token dummy-token-123' 'plain' | redact_bearer)"
expect_eq "multi-line stream" "$(printf '%s\n' 'CGroup: /x' '  `-1 bdk --bearer-token [REDACTED]' 'plain')" "$multi"
rc=0; printf 'a\n' | redact_bearer >/dev/null || rc=$?
expect_eq "redact_bearer exits 0" 0 "$rc"

svc_pipeline() { systemctl --no-pager --lines=0 status grokbot-relay.service | color_active; }

# Fake systemctl: prints a status block with a dummy token; exits 3 for status when FAKE_INACTIVE=1.
fake="$(mktemp -d)"
trap 'rm -rf "$fake"' EXIT
cat > "$fake/systemctl" <<'EOF'
#!/bin/sh
if [ "$1" = --no-pager ]; then
  printf '%s\n' '● grokbot-relay.service - Grok Bot relay' \
    '     Loaded: loaded (/etc/systemd/system/grokbot-relay.service; enabled)' \
    '     Active: active (running) since today' \
    '     CGroup: /system.slice/grokbot-relay.service' \
    '             └─4242 /opt/grokbot-relay/node/bin/node bdk serve --port 47800 --bearer-token dummy-token-123 --no-playground'
  [ "${FAKE_INACTIVE:-0}" = 1 ] && exit 3
  exit 0
fi
exit 0
EOF
chmod +x "$fake/systemctl"

check_masked() { # desc output
  if grep -q 'dummy-token-123' <<< "$2"; then bad "$1 (token visible)"; printf '%s\n' "$2" >&2
  elif grep -q -- '--bearer-token \[REDACTED\]' <<< "$2"; then ok "$1"
  else bad "$1 (no redacted flag)"; printf '%s\n' "$2" >&2; fi
}

for mode in plain color; do
  # The surrounding environment may set NO_COLOR; control it explicitly per mode.
  if [[ "$mode" == color ]]; then export GRB_COLOR=1; unset NO_COLOR || true; else unset GRB_COLOR || true; export NO_COLOR=1; fi
  rc=0; out="$(PATH="$fake:$PATH" cmd_status)" || rc=$?
  check_masked "cmd_status masks token ($mode)" "$out"
  expect_eq "cmd_status exits 0 ($mode)" 0 "$rc"
  rc=0; out="$(PATH="$fake:$PATH" FAKE_INACTIVE=1 cmd_status)" || rc=$?
  check_masked "cmd_status masks token when inactive ($mode)" "$out"
  expect_eq "cmd_status exits 0 when systemctl status exits 3 ($mode)" 0 "$rc"
  # cmd_svc needs root; exercise the same status pipeline it runs after start/restart.
  rc=0; out="$(PATH="$fake:$PATH" svc_pipeline)" || rc=$?
  check_masked "cmd_svc status pipeline masks token ($mode)" "$out"
  expect_eq "cmd_svc status pipeline exits 0 ($mode)" 0 "$rc"
  rc=0; out="$(PATH="$fake:$PATH" FAKE_INACTIVE=1 svc_pipeline)" || rc=$?
  expect_eq "cmd_svc status pipeline keeps inactive exit 3 via pipefail ($mode)" 3 "$rc"
  if [[ "$mode" == color ]]; then
    if grep -q $'\e\[1;' <<< "$out"; then ok "color mode still colors Active:"; else bad "color mode lost coloring"; fi
  fi
done
unset GRB_COLOR || true

if (( fail )); then echo "redact-bearer-token: failed" >&2; exit 1; fi
echo "redact-bearer-token: all checks passed"
