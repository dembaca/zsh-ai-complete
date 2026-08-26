#!/usr/bin/env bash
# Tests for lib/response.sh — fences, trailing commentary, prose rejection.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export AI_COMPLETE_ROOT="$ROOT"
# shellcheck source=../lib/response.sh
source "$ROOT/lib/response.sh"

pass=0
fail=0

expect_cmd() {
  local label="$1" raw="$2" want="$3"
  local got rc
  set +e
  got="$(ai_complete_extract_command "$raw" 2>/dev/null)"
  rc=$?
  set -e
  if [[ $rc -eq 0 && "$got" == "$want" ]]; then
    echo "PASS $label"
    pass=$((pass + 1))
  else
    echo "FAIL $label (rc=$rc)"
    echo "  want: $want"
    echo "  got:  $got"
    fail=$((fail + 1))
  fi
}

# rc 3: emitted anyway, but flagged as not-a-command
expect_flagged() {
  local label="$1" raw="$2"
  local got rc
  set +e
  got="$(ai_complete_extract_command "$raw" 2>/dev/null)"
  rc=$?
  set -e
  if [[ $rc -eq 3 && -n "$got" ]]; then
    echo "PASS flagged: $label"
    pass=$((pass + 1))
  else
    echo "FAIL expected flag+output: $label (rc=$rc, got: ${got:0:40})"
    fail=$((fail + 1))
  fi
}

# rc 1: nothing to show at all
expect_reject() {
  local label="$1" raw="$2"
  local got rc
  set +e
  got="$(ai_complete_extract_command "$raw" 2>/dev/null)"
  rc=$?
  set -e
  if [[ $rc -eq 1 && -z "$got" ]]; then
    echo "PASS reject: $label"
    pass=$((pass + 1))
  else
    echo "FAIL expected reject: $label (rc=$rc, got: ${got:0:40})"
    fail=$((fail + 1))
  fi
}

# well-behaved models
expect_cmd 'bare command' 'ls -la' 'ls -la'
expect_cmd 'surrounding whitespace' $'\n\n  git status  \n\n' 'git status'
expect_cmd 'chained command' 'cd /tmp && ls -la | head -5' 'cd /tmp && ls -la | head -5'

# markdown fences
expect_cmd 'fence with lang' $'```bash\nls -la\n```' 'ls -la'
expect_cmd 'fence without lang' $'```\nls -la\n```' 'ls -la'
expect_cmd 'fence with preamble' $'Here you go:\n```sh\ndu -sh *\n```' 'du -sh *'
expect_cmd 'inline fence' '```ls -la```' 'ls -la'
expect_cmd 'bare lang tag' $'bash\nls -la' 'ls -la'

# trailing commentary
expect_cmd 'trailing explanation' \
  $'openssl pkcs12 -in cert.p12 -nokeys -out cert.pem\nThis extracts the certificate.' \
  'openssl pkcs12 -in cert.p12 -nokeys -out cert.pem'
expect_cmd 'keeps continued line' \
  $'find . -name "*.log" \\\n  -delete' \
  $'find . -name "*.log" \\\n  -delete'

# reasoning traces — a closed one unwraps cleanly, a broken one gets flagged
expect_cmd 'closed think block' $'<think>\nThe user wants a listing.\n</think>\nls -la' 'ls -la'
expect_cmd 'prefilled open tag' \
  $'We need to answer the user. The intent is a listing.\n</think>\n\nls -la' 'ls -la'
expect_flagged 'unterminated think tag' \
  $'<think>\nThe user wants something. Let me consider the options and'
expect_flagged 'truncated trace, no tags at all' \
  "We need answer user's request: translate intent to shell command. Need output only raw shell command. Need produce command for macOS zsh. Intent: convert cert.p12 to pem and rsa priv key in separate files. Need likely use openssl pkcs12 to extract cert and key separately. If p12 contains"

# flagged but still emitted, so the user can see the model going wrong
expect_flagged 'prose opener' 'The command you want is openssl pkcs12 -in cert.p12 -out cert.pem'
# nothing to show
expect_reject 'empty' ''
expect_reject 'whitespace only' $'  \n\n  '
expect_reject 'think block only' $'<think>\nstill thinking\n</think>'

echo
echo "passed=$pass failed=$fail"
[[ $fail -eq 0 ]]
