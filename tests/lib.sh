#!/bin/sh
# tests/lib.sh: sourced by every tests/<name>.test.sh. Not run on its own.
#
# Isolation: HOME and TMPDIR point into a fresh scratch directory, removed at exit; a test writes only inside it.
#
# Assertions (each records one pass or one fail):
#   ok <label> <cmd...>        passes when the command exits 0; its output is kept in $T/cap for the report
#   rc_is <label> <n>          $rc, set by the test file's last run, is n
#   _record <label> <status>   passes when status is 0; a failure shows $T/cap
# Other helpers:
#   finish                     print passed=N failed=M and exit non-zero on any failure
#   have <tool>                true when the tool is on PATH
# Tests assert behaviour (exit status, the structured tokens a script prints), never the wording of prose.

ROOT=$(cd "$(dirname "$0")/.." && pwd -P) || exit 2
SELF=$(basename "$0" .test.sh)

T=$(mktemp -d "${TMPDIR:-/tmp}/cc-test.XXXXXX") || exit 2
T=$(cd "$T" && pwd -P)
trap 'rm -rf "$T"' EXIT
# An interrupt or a kill exits through the EXIT trap too, so the scratch directory is removed either way.
trap 'exit 130' INT
trap 'exit 143' TERM

mkdir -p "$T/home" "$T/tmp" || exit 2
HOME=$T/home
TMPDIR=$T/tmp
export HOME TMPDIR

passed=0
failed=0
rc=0

_record() { # label, status: passes on zero
  if [ "$2" -eq 0 ]; then
    passed=$((passed + 1))
  else
    failed=$((failed + 1))
    printf 'FAIL [%s]: %s\n' "$SELF" "$1"
    if [ -s "$T/cap" ]; then head -n 6 "$T/cap" | sed 's/^/    /'; fi
  fi
}

ok() {
  _l=$1
  shift
  "$@" >"$T/cap" 2>&1
  _record "$_l" $?
}

rc_is() {
  : >"$T/cap"
  [ "$rc" -eq "$2" ]
  _record "$1 (exit $rc, wanted $2)" $?
}

finish() {
  printf 'passed=%d failed=%d\n' "$passed" "$failed"
  [ "$failed" -eq 0 ]
  exit $?
}

# have <tool>: true when the tool is on PATH; tests that need an absent tool report a skip, not a pass.
have() { command -v "$1" >/dev/null 2>&1; }
