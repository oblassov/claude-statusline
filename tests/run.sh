#!/bin/sh
# tests/run.sh [target...]: run tests/<target>.test.sh for each target, or every test file when none is given.
# Each test file ends with a `passed=N failed=M` line; this runner adds the totals and exits non-zero when any
# file failed, did not print its line, or does not exist, and when no test file ran at all (an empty target, or no
# tests/*.test.sh), so a run that checked nothing is never green.
set -u

here=$(cd "$(dirname "$0")" && pwd -P) || exit 2
if [ "$#" -eq 0 ]; then
  targets=$(
    for f in "$here"/*.test.sh; do
      [ -e "$f" ] || continue
      f=${f##*/}
      printf '%s\n' "${f%.test.sh}"
    done
  )
else
  targets=$(printf '%s\n' "$@")
fi

total_pass=0
total_fail=0
bad=0
ran=0
while IFS= read -r t; do
  [ -n "$t" ] || continue
  f=$here/$t.test.sh
  if [ ! -f "$f" ]; then
    printf 'run: no such test: %s\n' "$t" >&2
    bad=1
    continue
  fi
  printf '== %s\n' "$t"
  ran=$((ran + 1))
  out=$(sh "$f" 2>&1)
  status=$?
  printf '%s\n' "$out"
  line=$(printf '%s\n' "$out" | grep -E '^passed=[0-9]+ failed=[0-9]+$' | tail -n 1)
  if [ -z "$line" ]; then
    printf 'run: %s printed no passed=N failed=M line\n' "$t" >&2
    bad=1
    continue
  fi
  p=${line#passed=}
  p=${p%% *}
  fl=${line##*failed=}
  total_pass=$((total_pass + p))
  total_fail=$((total_fail + fl))
  { [ "$status" -eq 0 ] && [ "$fl" -eq 0 ]; } || bad=1
done <<EOF
$targets
EOF
if [ "$ran" -eq 0 ]; then
  printf 'run: no test file ran\n' >&2
  bad=1
fi
printf 'passed=%d failed=%d\n' "$total_pass" "$total_fail"
[ "$bad" -eq 0 ] && [ "$total_fail" -eq 0 ]
