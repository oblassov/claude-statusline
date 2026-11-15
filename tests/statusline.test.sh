#!/bin/sh
# statusline: the script run as Claude Code runs it, with the status JSON on stdin. Observed: stdout, stderr,
# the exit status, and that nothing is written in the run's scratch directory. Every run gets TZ=UTC and
# LC_ALL=C (so reset times use English day names), no COLUMNS unless the case sets one, and a fresh scratch
# directory.
. "$(dirname "$0")/lib.sh"

have jq || {
  printf 'SKIP: jq is not installed\n'
  finish
}

SL=$ROOT/statusline
SH=$(command -v sh)
ESC=$(printf '\033')
c=0
# The four placeholders: the right side's end when the input has no prompt_cache or rate_limits.
P='cache - · misses - · 5h --% · 7d --%'

# Each run has a scratch directory $D ($T/run<n>) that is its working directory and its config directory
# (CLAUDE_CONFIG_DIR=$D/config), with XDG_CACHE_HOME=$D/cache. CLAUDE_CODE_AUTO_COMPACT_WINDOW and COLUMNS are
# cleared, so neither this repository's .claude/settings*.json, nor the human's ~/.claude, nor the shell's
# environment reaches a test.
#
# sl <json> [VAR=value... | env -u NAME...]: run the status line in a fresh scratch directory; stdout in $T/out,
#   stderr in $T/err, its exit status in $rc. A trailing `env -u NAME` unsets NAME for the script.
# sl_file <file> [...]: the same, with stdin read from a file.
# again <json> [...]: run again in the same scratch directory.
# put <path> <content>: write a file under the next run's scratch directory before it runs.
# put_user <json>: the next run's user settings, $D/config/settings.json.
next_dir() { printf '%s/run%d' "$T" $((c + 1)); }
put() {
  mkdir -p "$(dirname "$(next_dir)/$1")" && printf '%s' "$2" >"$(next_dir)/$1"
}
put_user() { put config/settings.json "$1"; }
_snap() { # every path under $D, and every file's checksum
  find "$D" 2>/dev/null | sort
  find "$D" -type f -exec cksum {} + 2>/dev/null | sort
}
_run() { # <stdin file> [VAR=value...]
  _f=$1
  shift
  _snap >"$T/before"
  (cd "$D" && env -u COLUMNS -u CLAUDE_CODE_AUTO_COMPACT_WINDOW CLAUDE_CONFIG_DIR="$D/config" \
    XDG_CACHE_HOME="$D/cache" TZ=UTC LC_ALL=C "$@" "$SH" "$SL") <"$_f" >"$T/out" 2>"$T/err"
  rc=$?
  _snap >"$T/after"
}
sl_file() {
  c=$((c + 1))
  D=$T/run$c
  mkdir -p "$D"
  _run "$@"
}
sl() {
  printf '%s' "$1" >"$T/in"
  shift
  sl_file "$T/in" "$@"
}
again() {
  printf '%s' "$1" >"$T/in"
  shift
  _run "$T/in" "$@"
}
# wrote_nothing <label>: the last run left its scratch directory exactly as it found it.
wrote_nothing() {
  diff "$T/before" "$T/after" >"$T/cap"
  _record "$1" $? 0
}

# _same <label> <expected>: $_got is exactly <expected>; a failure shows both, ESC as ^[.
_same() {
  printf 'expected: %s\nactual:   %s\n' "$2" "$_got" | sed "s/${ESC}/^[/g" >"$T/cap"
  [ "$_got" = "$2" ]
  _record "$1" $? 0
}
# text_is <label> <expected>: the last run's output, colour codes removed, is exactly <expected>.
text_is() {
  _got=$(sed "s/${ESC}\[[0-9;]*m//g" "$T/out")
  _same "$1" "$2"
}
# raw_is <label> <expected>: the last run's output, colour codes included, is exactly <expected>.
raw_is() {
  _got=$(cat "$T/out")
  _same "$1" "$2"
}
# raw_starts <label> <prefix>: the last run's output, colour codes included, begins with <prefix>.
raw_starts() {
  sed "s/${ESC}/^[/g" "$T/out" >"$T/cap"
  case $(cat "$T/out") in
    "$2"*) _s=0 ;;
    *) _s=1 ;;
  esac
  _record "$1" "$_s" 0
}

# one_line <label>: the last run printed exactly one newline-terminated line.
one_line() {
  : >"$T/cap"
  [ "$(wc -l <"$T/out" | tr -d ' ')" = 1 ] && [ -z "$(tail -c 1 "$T/out")" ]
  _record "$1" $? 0
}

# starts_reset <label>: the last run's output begins with the colour reset ESC[0m.
starts_reset() { raw_starts "$1" "${ESC}[0m"; }

# silent <label>: the last run printed nothing and exited 0.
silent() {
  cp "$T/out" "$T/cap"
  [ "$rc" -eq 0 ] && [ ! -s "$T/out" ]
  _record "$1" $? 0
}

# The sample input: Opus 5.5 at effort medium, 8500 + 5000 + 70500 = 84,000 used (output tokens never count) of
# 1,000,000.
SAMPLE_IN='{"model":{"id":"claude-opus-5-5"},"effort":{"level":"medium"},
 "context_window":{"context_window_size":1000000,"current_usage":{"input_tokens":8500,
 "cache_creation_input_tokens":5000,"cache_read_input_tokens":70500,"output_tokens":1200}}}'

# --- The thinnest path, input to line
sl "$SAMPLE_IN"
rc_is 'the sample input: exits 0' 0
one_line 'the sample input: prints exactly one line'
starts_reset 'the sample input: the line begins with a colour reset'
text_is 'the sample input: model, effort and context' "Opus 5.5 ◐ medium · 84k/1M 8% · $P"

# --- Errors: no jq, input that is not a JSON object
# The script runs no program but jq, so an empty PATH directory is enough.
mkdir -p "$T/nojq"
sl "$SAMPLE_IN" PATH="$T/nojq"
silent 'without jq on PATH: nothing printed, exit 0'
sl '{ broken'
silent 'invalid JSON: nothing printed, exit 0'
sl '[]'
silent 'a JSON array: nothing printed, exit 0'
sl ''
silent 'empty stdin: nothing printed, exit 0'
sl "$SAMPLE_IN {\"model\":{\"id\":\"claude-sonnet-5-5\"}}"
text_is 'error: several JSON values: only the first is used' "Opus 5.5 ◐ medium · 84k/1M 8% · $P"
# A NUL byte cannot sit in a shell string, so this run reads its input from a file.
printf '%s\000' "$SAMPLE_IN" >"$T/nul.in"
sl_file "$T/nul.in"
text_is 'error: a NUL byte after the input: the line is unaffected' "Opus 5.5 ◐ medium · 84k/1M 8% · $P"
ok 'error: a NUL byte after the input: nothing on stderr' [ ! -s "$T/err" ]

# --- The left part: effort signs, the name rule, display_name, Fable in orange. Every case has the same context,
# 84,000 of 1,000,000.
CW='"context_window":{"context_window_size":1000000,"current_usage":{"input_tokens":84000}}'
OPUS='"model":{"id":"claude-opus-5-5","display_name":"Opus 5.5 (1M context)"}'

sl "{$OPUS,\"effort\":{\"level\":\"low\"},$CW}"
text_is 'effort low gets its sign' "Opus 5.5 ○ low · 84k/1M 8% · $P"
sl "{$OPUS,\"effort\":{\"level\":\"medium\"},$CW}"
text_is 'effort medium gets its sign' "Opus 5.5 ◐ medium · 84k/1M 8% · $P"
sl "{$OPUS,\"effort\":{\"level\":\"high\"},$CW}"
text_is 'effort high gets its sign' "Opus 5.5 ● high · 84k/1M 8% · $P"
sl "{$OPUS,\"effort\":{\"level\":\"xhigh\"},$CW}"
text_is 'effort xhigh gets its sign' "Opus 5.5 ◉ xhigh · 84k/1M 8% · $P"
sl "{$OPUS,\"effort\":{\"level\":\"max\"},$CW}"
text_is 'effort max gets its sign' "Opus 5.5 ◈ max · 84k/1M 8% · $P"
sl "{$OPUS,\"effort\":{\"level\":\"ultra\"},$CW}"
text_is 'an unknown level shows its word without a sign' "Opus 5.5 ultra · 84k/1M 8% · $P"
sl "{$OPUS,$CW}"
text_is 'no effort field shows the model alone' "Opus 5.5 · 84k/1M 8% · $P"
sl "{$OPUS,\"effort\":{\"level\":5},$CW}"
text_is 'error: a non-string effort level is treated as absent' "Opus 5.5 · 84k/1M 8% · $P"
sl "{$OPUS,\"effort\":{\"level\":\"\"},$CW}"
text_is 'error: an empty effort level is treated as absent' "Opus 5.5 · 84k/1M 8% · $P"
sl "{$OPUS,\"effort\":{\"level\":\"  \"},$CW}"
text_is 'error: a blank effort level is treated as absent' "Opus 5.5 · 84k/1M 8% · $P"

sl "{\"model\":{\"id\":\"claude-haiku-4-5-20251001\"},$CW}"
text_is 'a dated ID drops its date' "Haiku 4.5 · 84k/1M 8% · $P"
sl "{\"model\":{\"id\":\"claude-sonnet-4-6[1m]\"},$CW}"
text_is 'a [1m] ID drops the suffix' "Sonnet 4.6 · 84k/1M 8% · $P"
sl "{\"model\":{\"id\":\"us.anthropic.claude-opus-4-8\"},$CW}"
text_is 'a provider prefix is dropped' "Opus 4.8 · 84k/1M 8% · $P"
sl "{\"model\":{\"id\":\"claude-opus-5\"},$CW}"
text_is 'a major version alone' "Opus 5 · 84k/1M 8% · $P"
sl "{\"model\":{\"id\":\"claude-fable-5-2\"},$CW}"
text_is 'a Fable ID shows the short name' "Fable 5.2 · 84k/1M 8% · $P"

sl "{\"model\":{\"id\":\"my-gateway-opus\",\"display_name\":\"Opus via Gateway\"},$CW}"
text_is 'an ID outside the rule shows display_name' "Opus via Gateway · 84k/1M 8% · $P"
sl "{\"model\":{\"id\":\"claude-3-5-sonnet-20241022\",\"display_name\":\"Claude 3.5 Sonnet\"},$CW}"
text_is 'an old-style ID shows display_name' "Claude 3.5 Sonnet · 84k/1M 8% · $P"
sl "{\"model\":{\"id\":\"my-gateway-opus\",\"display_name\":\"Opus\\tvia\\nGateway\"},$CW}"
text_is 'control characters in display_name become spaces' "Opus via Gateway · 84k/1M 8% · $P"
sl "{\"model\":{\"id\":\"gw\",\"display_name\":\"\"},$CW}"
text_is 'error: an empty display_name: no left part' "84k/1M 8% · $P"
sl "{\"model\":{\"id\":\"gw\",\"display_name\":\"  \"},$CW}"
text_is 'error: a blank display_name: no left part' "84k/1M 8% · $P"
sl "{\"model\":{\"id\":\"gw\",\"display_name\":\"\\n\"},$CW}"
text_is 'error: a display_name of control characters only: no left part' "84k/1M 8% · $P"
sl "{\"model\":{\"id\":\"my-gateway-opus\"},\"effort\":{\"level\":\"medium\"},$CW}"
text_is 'no usable model: no left part, effort included' "84k/1M 8% · $P"
sl "{\"effort\":{\"level\":\"medium\"},$CW}"
text_is 'no model at all: no left part' "84k/1M 8% · $P"

sl "{\"model\":{\"id\":\"claude-fable-5-2\"},\"effort\":{\"level\":\"low\"},$CW}"
raw_starts 'the whole Fable left part is orange' "${ESC}[0m${ESC}[38;5;208mFable 5.2 ○ low${ESC}[0m · "
sl "{\"model\":{\"id\":\"us.anthropic.claude-fable-5-2\"},$CW}"
raw_starts 'a prefixed Fable ID is orange' "${ESC}[0m${ESC}[38;5;208mFable 5.2${ESC}[0m · "
sl "{\"model\":{\"id\":\"gw-x\",\"display_name\":\"Fable via Gateway\"},$CW}"
raw_starts 'a display_name containing fable is orange' "${ESC}[0m${ESC}[38;5;208mFable via Gateway${ESC}[0m · "
sl "{$OPUS,\"effort\":{\"level\":\"medium\"},$CW}"
raw_starts 'an Opus left part has no colour' "${ESC}[0mOpus 5.5 ◐ medium · "

# --- Bedrock and Vertex model IDs. Each ID is also its display_name, as Claude Code may send it.
HIGH='"effort":{"level":"high"}'
idn() { # <model.id>: the ID as both model.id and display_name, effort high, the usual context
  sl "{\"model\":{\"id\":\"$1\",\"display_name\":\"$1\"},$HIGH,$CW}"
}
idn anthropic.claude-opus-4-6-v1
text_is 'a Bedrock ID shows the short name' "Opus 4.6 ● high · 84k/1M 8% · $P"
idn global.anthropic.claude-sonnet-4-5-20250929-v1:0
text_is 'a Bedrock ID with a date and -v1:0' "Sonnet 4.5 ● high · 84k/1M 8% · $P"
idn us.anthropic.claude-opus-4-8-v1:0
text_is 'a Bedrock ID with -v1:0' "Opus 4.8 ● high · 84k/1M 8% · $P"
idn anthropic.claude-3-5-sonnet-20241022-v2:0
text_is 'an old-style Bedrock ID shows display_name' "anthropic.claude-3-5-sonnet-20241022-v2:0 ● high · 84k/1M 8% · $P"
idn arn:aws:bedrock:us-east-1:123456789012:inference-profile/us.anthropic.claude-opus-4-8-v1:0
text_is 'an inference-profile ARN shows the short name' "Opus 4.8 ● high · 84k/1M 8% · $P"
idn claude-sonnet-4-5@20250929
text_is 'a Vertex ID with @date' "Sonnet 4.5 ● high · 84k/1M 8% · $P"
idn claude-opus-5@20261001
text_is 'a Vertex ID with a major version alone' "Opus 5 ● high · 84k/1M 8% · $P"
idn 'us.anthropic.claude-opus-4-8-v1:0[1m]'
text_is 'a Bedrock ending followed by [1m]' "Opus 4.8 ● high · 84k/1M 8% · $P"
for id in claude-opus-4-8@default claude-opus-4-8-vintage claude-opus-4-8@2025 claude-opus-4-8-v1:0:2 claude-opus-4-8-v; do
  sl "{\"model\":{\"id\":\"$id\",\"display_name\":\"Opus GW\"},$HIGH,$CW}"
  text_is "any other ending shows display_name: $id" "Opus GW ● high · 84k/1M 8% · $P"
done
idn us.anthropic.claude-fable-5-2-v1:0
raw_starts 'a Bedrock Fable ID shows the short name, all orange' "${ESC}[0m${ESC}[38;5;208mFable 5.2 ● high${ESC}[0m · "

# --- Effort levels in another case or with surrounding spaces.
lvl() { # <effort.level as a JSON string literal>: Opus 5.5 at that level, the usual context
  sl "{$OPUS,\"effort\":{\"level\":$1},$CW}"
}
lvl '" high "'
text_is 'a level with surrounding spaces is trimmed and gets its sign' "Opus 5.5 ● high · 84k/1M 8% · $P"
lvl '"High"'
text_is 'a known level in another case: High' "Opus 5.5 ● high · 84k/1M 8% · $P"
lvl '"HIGH"'
text_is 'a known level in another case: HIGH' "Opus 5.5 ● high · 84k/1M 8% · $P"
lvl '"LOW"'
text_is 'a known level in another case: LOW' "Opus 5.5 ○ low · 84k/1M 8% · $P"
lvl '"Medium"'
text_is 'a known level in another case: Medium' "Opus 5.5 ◐ medium · 84k/1M 8% · $P"
lvl '" XHigh"'
text_is 'a known level in another case: " XHigh"' "Opus 5.5 ◉ xhigh · 84k/1M 8% · $P"
lvl '"MAX "'
text_is 'a known level in another case: "MAX "' "Opus 5.5 ◈ max · 84k/1M 8% · $P"
lvl '" Ultra "'
text_is 'an unknown level is trimmed and keeps its case' "Opus 5.5 Ultra · 84k/1M 8% · $P"
lvl '"x high"'
text_is 'spaces inside a level are kept: an unknown level' "Opus 5.5 x high · 84k/1M 8% · $P"
lvl '"high\n"'
text_is 'a control character becomes a space, then is trimmed' "Opus 5.5 ● high · 84k/1M 8% · $P"
lvl '"\n"'
text_is 'error: a level blank after cleaning is treated as absent' "Opus 5.5 · 84k/1M 8% · $P"

# --- display_name loses its surrounding spaces, by the same rule as effort.
dn() { # <display_name as a JSON string literal>: an ID outside the rule, no effort, no context_window
  sl "{\"model\":{\"id\":\"my-gateway-opus\",\"display_name\":$1}}"
}
dn '"  Opus GW  "'
text_is 'display_name is trimmed' "Opus GW · -/- --% · $P"
dn '"Opus  GW"'
text_is 'spaces inside display_name are kept' "Opus  GW · -/- --% · $P"
dn '"\tOpus GW\n"'
text_is 'control characters in display_name become spaces, then are trimmed' "Opus GW · -/- --% · $P"
sl "{\"model\":{\"id\":5,\"display_name\":\"Opus GW\"},$CW}"
text_is 'error: a non-string model.id shows display_name' "Opus GW · 84k/1M 8% · $P"

# --- The context segment. No model, so the line is the segment, then the placeholders.
# used = input + cache creation + cache read; output tokens never count; numbers and percentage round down.
ctx() { # <context_window JSON> [VAR=value...]
  _j=$1
  shift
  sl "{\"context_window\":$_j}" "$@"
}
G="${ESC}[0m${ESC}[32m"
Y="${ESC}[0m${ESC}[33m"
R="${ESC}[0m${ESC}[31m"
E="${ESC}[0m"

# Whatever the cap, green below 85,000 used, yellow from 85,000, red from 170,000.
ctx '{"context_window_size":1000000,"current_usage":{"input_tokens":84999}}'
raw_is 'context 84,999 used is green' "${G}84k/1M 8%$E · $P"
ctx '{"context_window_size":1000000,"current_usage":{"input_tokens":85000}}'
raw_is 'context 85,000 used is yellow' "${Y}85k/1M 8%$E · $P"
ctx '{"context_window_size":1000000,"current_usage":{"input_tokens":169999}}'
raw_is 'context 169,999 used is yellow' "${Y}169k/1M 16%$E · $P"
ctx '{"context_window_size":1000000,"current_usage":{"input_tokens":170000}}'
raw_is 'context 170,000 used is red' "${R}170k/1M 17%$E · $P"
ctx '{"context_window_size":1000000,"current_usage":{"input_tokens":1000,"cache_creation_input_tokens":1000,"cache_read_input_tokens":100000,"output_tokens":50000}}'
raw_is 'the three input counts are summed, output tokens are not' "${Y}102k/1M 10%$E · $P"
ctx '{"context_window_size":200000,"current_usage":{"input_tokens":199999}}'
raw_is '199,999 of 200,000 is 99%, red' "${R}199k/200k 99%$E · $P"

ctx '{"context_window_size":1000000,"current_usage":null}'
raw_is 'no usage yet shows the context window' "${G}-/1M --%$E · $P"
ctx '{"current_usage":null}'
raw_is 'no usage and no size' "${G}-/- --%$E · $P"
sl '{}'
raw_is 'no context_window at all' "${G}-/- --%$E · $P"
ctx '{"current_usage":{"input_tokens":84000}}'
raw_is 'usage without a size shows no numbers' "${G}-/- --%$E · $P"
for u in '{}' '{"output_tokens":1200}' '{"input_tokens":"x"}'; do
  ctx "{\"context_window_size\":1000000,\"current_usage\":$u}"
  raw_is "a usage object without counts is no usage: $u" "${G}-/1M --%$E · $P"
done
ctx '{"context_window_size":1000000,"current_usage":{"input_tokens":5000,"cache_read_input_tokens":"x"}}'
raw_is 'one numeric count is enough for a sum' "${G}5k/1M 0%$E · $P"
ctx '{"context_window_size":1000000,"current_usage":{"input_tokens":0}}'
raw_is 'a numeric 0 is a real zero' "${G}0k/1M 0%$E · $P"
ctx '{"current_usage":{}}'
raw_is 'a usage object without counts and no size' "${G}-/- --%$E · $P"
ctx '{"context_window_size":1000000,"current_usage":5}'
raw_is 'error: a numeric usage is no usage' "${G}-/1M --%$E · $P"

ctx '{"context_window_size":"big","current_usage":{"input_tokens":84000}}'
raw_is 'error: a non-numeric size is treated as absent' "${G}-/- --%$E · $P"
ctx '{"context_window_size":0,"current_usage":{"input_tokens":84000}}'
raw_is 'error: a size of 0 is not usable' "${G}-/- --%$E · $P"
ctx '{"context_window_size":1000000,"current_usage":"lots"}'
raw_is 'error: a non-object usage is treated as no usage' "${G}-/1M --%$E · $P"
ctx '{"context_window_size":1000000,"current_usage":{"input_tokens":"x","cache_read_input_tokens":84000}}'
raw_is 'error: a non-numeric token count is left out of the sum' "${G}84k/1M 8%$E · $P"

# --- Token counts. Below 1,000,000 floored to thousands; from 1,000,000 floored to one decimal of millions, ".0"
# dropped; for used and cap alike.
ctx '{"context_window_size":1000000,"current_usage":{"input_tokens":999999}}'
text_is '999,999 of 1,000,000 is 999k/1M' "999k/1M 99% · $P"
ctx '{"context_window_size":200000,"current_usage":{"input_tokens":199999}}'
text_is '199,999 of 200,000 is 199k/200k' "199k/200k 99% · $P"
ctx '{"context_window_size":2000000,"current_usage":{"input_tokens":1234567}}'
text_is '1,234,567 of 2,000,000 is 1.2M/2M, 61%' "1.2M/2M 61% · $P"
ctx '{"context_window_size":2000000,"current_usage":{"input_tokens":1000000}}'
text_is '1,000,000 of 2,000,000 is 1M/2M, the .0 dropped' "1M/2M 50% · $P"
ctx '{"context_window_size":1500000,"current_usage":{"input_tokens":84000}}'
text_is 'a size of 1,500,000 is 1.5M' "84k/1.5M 5% · $P"
ctx '{"context_window_size":1000000,"current_usage":null}'
text_is 'no usage of 1,000,000 is -/1M' "-/1M --% · $P"

# --- The cap is the auto-compact window in effect, from CLAUDE_CODE_AUTO_COMPACT_WINDOW and the user settings file.
W220='{"modelSettings":{"claude-opus-5-5":{"autoCompactWindow":220000}}}'
put_user "$W220"
sl "{$OPUS,$HIGH,$CW}"
rc_is 'an auto-compact window in the user settings: exit 0' 0
raw_is 'the cap is the per-model auto-compact window, the context green' "${E}Opus 5.5 ● high · ${ESC}[32m84k/220k 38%$E · $P"
put_user "$W220"
sl "{$OPUS,$HIGH,\"context_window\":{\"context_window_size\":1000000,\"current_usage\":{\"input_tokens\":170000}}}"
raw_is '170,000 of a 220k auto-compact window is red' "${E}Opus 5.5 ● high · ${ESC}[31m170k/220k 77%$E · $P"

# With no auto-compact window set, the cap is context_window_size.
sl "{$OPUS,$HIGH,$CW}"
text_is 'no settings file: the cap is context_window_size' "Opus 5.5 ● high · 84k/1M 8% · $P"
for w in '{"modelSettings":{"claude-opus-5-5":{"autoCompactWindow":"auto"}}}' '{"autoCompactWindow":null}' \
  '{"modelSettings":{"claude-sonnet-5-5":{"autoCompactWindow":300000}}}'; do
  put_user "$w"
  sl "{$OPUS,$HIGH,$CW}"
  text_is "no auto-compact window for the model: the cap is context_window_size: $w" "Opus 5.5 ● high · 84k/1M 8% · $P"
done

# Within one file the per-model value beats the top-level one; a model without its own entry, or outside the name
# rule, gets the top-level value.
W_BOTH='{"autoCompactWindow":300000,"modelSettings":{"claude-opus-5-5":{"autoCompactWindow":220000}}}'
put_user "$W_BOTH"
sl "{$OPUS,$HIGH,$CW}"
text_is 'Opus 5.5 gets its per-model auto-compact window' "Opus 5.5 ● high · 84k/220k 38% · $P"
put_user "$W_BOTH"
sl "{\"model\":{\"id\":\"claude-sonnet-5-5\"},$HIGH,$CW}"
text_is 'Sonnet 5.5, with no entry, gets the top-level auto-compact window' "Sonnet 5.5 ● high · 84k/300k 28% · $P"
put_user "$W_BOTH"
sl "{\"model\":{\"id\":\"my-gateway-opus\",\"display_name\":\"Opus GW\"},$HIGH,$CW}"
text_is 'an ID outside the name rule gets the top-level auto-compact window' "Opus GW ● high · 84k/300k 28% · $P"

# The per-model entry is found by the canonical name the name rule takes from model.id.
W_TWO='{"modelSettings":{"claude-opus-5-5":{"autoCompactWindow":220000},"claude-haiku-4-5":{"autoCompactWindow":150000}}}'
mid() { # <model.id> <display_name>: user settings W_TWO, effort high, the usual context
  put_user "$W_TWO"
  sl "{\"model\":{\"id\":\"$1\",\"display_name\":\"$2\"},$HIGH,$CW}"
}
mid 'claude-opus-5-5[1m]' 'Opus 5.5 (1M context)'
text_is 'a [1m] ID finds claude-opus-5-5' "Opus 5.5 ● high · 84k/220k 38% · $P"
mid claude-haiku-4-5-20251001 'Haiku 4.5'
text_is 'a dated ID finds claude-haiku-4-5' "Haiku 4.5 ● high · 84k/150k 56% · $P"
mid us.anthropic.claude-haiku-4-5-20251001-v1:0 'Haiku 4.5'
text_is 'a Bedrock ID finds claude-haiku-4-5' "Haiku 4.5 ● high · 84k/150k 56% · $P"
mid my-gateway-opus 'Opus GW'
text_is 'an ID outside the name rule gets no per-model auto-compact window' "Opus GW ● high · 84k/1M 8% · $P"

# A settings value outside the accepted forms (a number from 100,000 to 1,000,000, or "auto") is skipped and the next
# source decides; here, the top-level 300,000.
opus_x() { # <per-model autoCompactWindow JSON>: top-level 300,000, Opus 5.5 at high, the usual context
  put_user "{\"autoCompactWindow\":300000,\"modelSettings\":{\"claude-opus-5-5\":{\"autoCompactWindow\":$1}}}"
  sl "{$OPUS,$HIGH,$CW}"
}
for x in 99999 1000001 '"220000"' true null '{}'; do
  opus_x "$x"
  text_is "a per-model value of $x is skipped: the top-level auto-compact window decides" "Opus 5.5 ● high · 84k/300k 28% · $P"
done
opus_x 100000
text_is 'the lower bound 100,000 is accepted' "Opus 5.5 ● high · 84k/100k 84% · $P"
opus_x 1000000
text_is 'the upper bound 1,000,000 is accepted' "Opus 5.5 ● high · 84k/1M 8% · $P"
opus_x '"auto"'
text_is 'a per-model "auto" decides: no auto-compact window, over the top-level one' "Opus 5.5 ● high · 84k/1M 8% · $P"
for m in 5 '{"claude-opus-5-5":5}'; do
  put_user "{\"autoCompactWindow\":300000,\"modelSettings\":$m}"
  sl "{$OPUS,$HIGH,$CW}"
  text_is "error: modelSettings $m: no per-model value, the top-level auto-compact window applies" "Opus 5.5 ● high · 84k/300k 28% · $P"
done

# An auto-compact window above context_window_size is capped at it.
put_user "$W220"
sl "{$OPUS,$HIGH,\"context_window\":{\"context_window_size\":200000,\"current_usage\":{\"input_tokens\":84000}}}"
text_is 'a 220k auto-compact window on a 200k context window is capped at 200k' "Opus 5.5 ● high · 84k/200k 42% · $P"

# no_window <label>: the last run exited 0 with nothing on stderr, and no auto-compact window applied: Opus 5.5 at
# high, 84,000 of context_window_size.
no_window() {
  rc_is "$1: exit 0" 0
  text_is "$1: the cap is context_window_size" "Opus 5.5 ● high · 84k/1M 8% · $P"
  ok "$1: nothing on stderr" [ ! -s "$T/err" ]
}

# The user settings are ${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json. Each case has the 220k auto-compact window
# in $D/config and a 300,000 top-level one in $D/home/.claude, with HOME=$D/home.
two_homes() { # [VAR=value... | env -u NAME...]: both settings files staged, Opus 5.5 at high, the usual context
  put_user "$W220"
  put home/.claude/settings.json '{"autoCompactWindow":300000}'
  sl "{$OPUS,$HIGH,$CW}" HOME="$(next_dir)/home" "$@"
}
two_homes
text_is 'CLAUDE_CONFIG_DIR set: its settings decide, not those under HOME' "Opus 5.5 ● high · 84k/220k 38% · $P"
two_homes CLAUDE_CONFIG_DIR=
text_is 'CLAUDE_CONFIG_DIR empty: $HOME/.claude/settings.json is used' "Opus 5.5 ● high · 84k/300k 28% · $P"
two_homes env -u CLAUDE_CONFIG_DIR
text_is 'CLAUDE_CONFIG_DIR unset: $HOME/.claude/settings.json is used' "Opus 5.5 ● high · 84k/300k 28% · $P"
for u in 'CLAUDE_CONFIG_DIR= env -u HOME' 'env -u CLAUDE_CONFIG_DIR -u HOME'; do
  # shellcheck disable=SC2086 # $u is split into its words on purpose
  two_homes $u
  no_window "error: HOME unset, $u: no user settings"
done

# Every run reads the user settings afresh: a changed file shows in the next run.
put_user "$W220"
sl "{$OPUS,$HIGH,$CW}"
text_is 'settings read afresh: the first run shows the 220k auto-compact window' "Opus 5.5 ● high · 84k/220k 38% · $P"
printf '%s' '{"autoCompactWindow":300000}' >"$D/config/settings.json"
again "{$OPUS,$HIGH,$CW}"
text_is 'settings read afresh: after the file changes, the next run shows 300k' "Opus 5.5 ● high · 84k/300k 28% · $P"

# Errors: a user settings file that cannot be used is skipped; the cap is context_window_size, nothing on stderr,
# exit 0. (A missing file is the "no settings file" case above.)
for s in '{ broken' '' '{"autoCompactWindow":30' '[]' '5'; do
  put_user "$s"
  sl "{$OPUS,$HIGH,$CW}"
  no_window "error: user settings '$s': skipped"
done
mkdir -p "$(next_dir)/config/settings.json"
sl "{$OPUS,$HIGH,$CW}"
no_window 'error: user settings a directory: skipped'
if [ "$(id -u)" -ne 0 ]; then
  put_user '{"autoCompactWindow":300000}'
  chmod 000 "$(next_dir)/config/settings.json"
  sl "{$OPUS,$HIGH,$CW}"
  no_window 'error: user settings unreadable: skipped'
  chmod 644 "$D/config/settings.json"
else
  printf 'SKIP: the unreadable user settings case needs a non-root user\n'
fi

# CLAUDE_CODE_AUTO_COMPACT_WINDOW beats the settings file: digits, optionally followed by k or M; below 100,000 counts
# as 100,000, above 1,000,000 as 1,000,000; anything else is ignored.
envw() { # <CLAUDE_CODE_AUTO_COMPACT_WINDOW>: user settings with a top-level 300,000, Opus 5.5 at high
  put_user '{"autoCompactWindow":300000}'
  sl "{$OPUS,$HIGH,$CW}" CLAUDE_CODE_AUTO_COMPACT_WINDOW="$1"
}
envw 500000
text_is 'the env var 500000 beats the settings file' "Opus 5.5 ● high · 84k/500k 16% · $P"
envw 500k
text_is 'the env var 500k is 500,000' "Opus 5.5 ● high · 84k/500k 16% · $P"
envw 1M
text_is 'the env var 1M is 1,000,000' "Opus 5.5 ● high · 84k/1M 8% · $P"
envw 200
text_is 'the env var 200 counts as the 100,000 minimum' "Opus 5.5 ● high · 84k/100k 84% · $P"
envw 2000000
text_is 'the env var 2000000 counts as the 1,000,000 maximum' "Opus 5.5 ● high · 84k/1M 8% · $P"
for v in big 1.5M 500K -5 ''; do
  envw "$v"
  text_is "an unusable env var '$v' is ignored: the settings file decides" "Opus 5.5 ● high · 84k/300k 28% · $P"
done

# The env var is capped at context_window_size too.
put_user "$W220"
sl "{$OPUS,$HIGH,\"context_window\":{\"context_window_size\":200000,\"current_usage\":{\"input_tokens\":84000}}}" \
  CLAUDE_CODE_AUTO_COMPACT_WINDOW=1M
text_is 'the env var 1M on a 200k model is capped at 200k' "Opus 5.5 ● high · 84k/200k 42% · $P"

# Errors: a broken user settings file does not stop the env var.
put_user '{ broken'
sl "{$OPUS,$HIGH,$CW}" CLAUDE_CODE_AUTO_COMPACT_WINDOW=500k
text_is 'error: user settings { broken with the env var 500k: the env var decides' "Opus 5.5 ● high · 84k/500k 16% · $P"

# seg <sgr> <text>: one coloured segment as the script draws it.
seg() { printf '%s[%sm%s%s[0m' "$ESC" "$1" "$2" "$ESC"; }
NOCTX=$(seg 32 '-/- --%')

# --- Prompt cache and misses. No model, no context, no rate limits: the line is
# "-/- --% · <cache> · <misses> · 5h --% · 7d --%". The countdown is the minutes left, rounded up. 1h: yellow under
# 1800 s, red under 360 s. 5m: yellow under 150 s, red under 30 s. Each offset sits mid-minute (or, for 5m red, just
# under 30 s), so a slow run still sees the same minutes and colour.
pc() { # <prompt_cache members> [VAR=value...]
  _j=$1
  shift
  sl "{\"prompt_cache\":{$_j}}" "$@"
}
now=$(date +%s)

pc "\"caching_observed\":true,\"warm\":true,\"ttl\":\"1h\",\"expires_at\":$((now + 2010)),\"misses\":0"
raw_is 'cache 1h, 2010 s left: 34m green' "$E$NOCTX · $(seg 32 'cache 34m') · $(seg 32 'misses 0') · 5h --% · 7d --%"
pc "\"caching_observed\":true,\"warm\":true,\"ttl\":\"1h\",\"expires_at\":$((now + 990)),\"misses\":0"
raw_is 'cache 1h, 990 s left: 17m yellow' "$E$NOCTX · $(seg 33 'cache 17m') · $(seg 32 'misses 0') · 5h --% · 7d --%"
pc "\"caching_observed\":true,\"warm\":true,\"ttl\":\"1h\",\"expires_at\":$((now + 270)),\"misses\":0"
raw_is 'cache 1h, 270 s left: 5m red' "$E$NOCTX · $(seg 31 'cache 5m') · $(seg 32 'misses 0') · 5h --% · 7d --%"
pc "\"caching_observed\":true,\"warm\":true,\"ttl\":\"5m\",\"expires_at\":$((now + 210)),\"misses\":0"
raw_is 'cache 5m, 210 s left: 4m green' "$E$NOCTX · $(seg 32 'cache 4m') · $(seg 32 'misses 0') · 5h --% · 7d --%"
pc "\"caching_observed\":true,\"warm\":true,\"ttl\":\"5m\",\"expires_at\":$((now + 90)),\"misses\":0"
raw_is 'cache 5m, 90 s left: 2m yellow' "$E$NOCTX · $(seg 33 'cache 2m') · $(seg 32 'misses 0') · 5h --% · 7d --%"
pc "\"caching_observed\":true,\"warm\":true,\"ttl\":\"5m\",\"expires_at\":$((now + 29)),\"misses\":0"
raw_is 'cache 5m, 29 s left: 1m red' "$E$NOCTX · $(seg 31 'cache 1m') · $(seg 32 'misses 0') · 5h --% · 7d --%"
pc "\"caching_observed\":true,\"warm\":true,\"expires_at\":$((now + 90)),\"misses\":0"
raw_is 'a cache with no ttl is treated as 5m (90 s left is yellow, not red)' "$E$NOCTX · $(seg 33 'cache 2m') · $(seg 32 'misses 0') · 5h --% · 7d --%"

pc "\"caching_observed\":true,\"warm\":false,\"ttl\":\"1h\",\"expires_at\":$((now + 2000)),\"misses\":0"
raw_is 'a cache not warm is cold, blue' "$E$NOCTX · $(seg 34 'cache cold') · $(seg 32 'misses 0') · 5h --% · 7d --%"
pc "\"caching_observed\":true,\"warm\":true,\"ttl\":\"1h\",\"expires_at\":$((now - 10)),\"misses\":0"
raw_is 'a cache whose expires_at is in the past is cold' "$E$NOCTX · $(seg 34 'cache cold') · $(seg 32 'misses 0') · 5h --% · 7d --%"
pc '"caching_observed":true,"warm":true,"ttl":"1h","expires_at":null,"misses":0'
raw_is 'a cache whose expires_at is null is cold' "$E$NOCTX · $(seg 34 'cache cold') · $(seg 32 'misses 0') · 5h --% · 7d --%"
pc '"caching_observed":true,"warm":true,"ttl":"1h","expires_at":"soon","misses":0'
raw_is 'error: a non-numeric expires_at is treated as absent: cold' "$E$NOCTX · $(seg 34 'cache cold') · $(seg 32 'misses 0') · 5h --% · 7d --%"
pc '"caching_observed":true,"warm":true,"ttl":"1h","expires_at":1e300,"misses":0'
raw_is 'error: an expires_at far beyond the TTL shows the TTL: 60m green' "$E$NOCTX · $(seg 32 'cache 60m') · $(seg 32 'misses 0') · 5h --% · 7d --%"
pc "\"caching_observed\":true,\"warm\":true,\"ttl\":\"5m\",\"expires_at\":$((now + 310)),\"misses\":0"
raw_is 'error: a local clock 10 s behind: 310 s left on a 5m cache shows 5m green' "$E$NOCTX · $(seg 32 'cache 5m') · $(seg 32 'misses 0') · 5h --% · 7d --%"

pc '"caching_observed":true,"warm":false,"misses":3'
raw_is '3 misses yellow' "$E$NOCTX · $(seg 34 'cache cold') · $(seg 33 'misses 3') · 5h --% · 7d --%"
pc '"caching_observed":true,"warm":false,"misses":5'
raw_is '5 misses yellow' "$E$NOCTX · $(seg 34 'cache cold') · $(seg 33 'misses 5') · 5h --% · 7d --%"
pc '"caching_observed":true,"warm":false,"misses":6'
raw_is '6 misses red' "$E$NOCTX · $(seg 34 'cache cold') · $(seg 31 'misses 6') · 5h --% · 7d --%"
pc '"caching_observed":true,"warm":false,"misses":"x"'
raw_is 'error: non-numeric misses: the misses placeholder' "$E$NOCTX · $(seg 34 'cache cold') · misses - · 5h --% · 7d --%"
pc "\"caching_observed\":false,\"warm\":true,\"ttl\":\"1h\",\"expires_at\":$((now + 2000)),\"misses\":0"
raw_is 'caching not observed: both placeholders' "$E$NOCTX · $P"
pc "\"caching_observed\":\"true\",\"warm\":true,\"ttl\":\"1h\",\"expires_at\":$((now + 2000)),\"misses\":0"
raw_is 'error: a non-boolean caching_observed: both placeholders' "$E$NOCTX · $P"

# --- Rate limits (TZ=UTC). No model, no context, no prompt cache: the line is "-/- --% · cache - · misses - · ...".
# 1794610800 = 2026-11-13 23:00 UTC; 1794974400 = 2026-11-18 04:00 UTC, a Wednesday. Green below 75%, yellow from 75%,
# red from 90%, on the percentage rounded down.
rl() { # <rate_limits members> [VAR=value...]
  _j=$1
  shift
  sl "{\"rate_limits\":{$_j}}" "$@"
}

rl '"five_hour":{"used_percentage":10.7,"resets_at":1794610800},"seven_day":{"used_percentage":42,"resets_at":1794974400}'
raw_is '5h and 7d with their reset times' "$E$NOCTX · cache - · misses - · $(seg 32 '5h 10% 23:00') · $(seg 32 '7d 42% Wed 04:00')"
rl '"five_hour":{"used_percentage":74.9,"resets_at":1794610800}'
raw_is '5h at 74.9% is 74%, green' "$E$NOCTX · cache - · misses - · $(seg 32 '5h 74% 23:00') · 7d --%"
rl '"five_hour":{"used_percentage":75,"resets_at":1794610800}'
raw_is '5h at 75% is yellow' "$E$NOCTX · cache - · misses - · $(seg 33 '5h 75% 23:00') · 7d --%"
rl '"five_hour":{"used_percentage":89.9,"resets_at":1794610800}'
raw_is '5h at 89.9% is 89%, yellow' "$E$NOCTX · cache - · misses - · $(seg 33 '5h 89% 23:00') · 7d --%"
rl '"seven_day":{"used_percentage":90,"resets_at":1794974400}'
raw_is '7d at 90% is red' "$E$NOCTX · cache - · misses - · 5h --% · $(seg 31 '7d 90% Wed 04:00')"
rl '"five_hour":{"used_percentage":10}'
raw_is 'without resets_at, label and percentage only' "$E$NOCTX · cache - · misses - · $(seg 32 '5h 10%') · 7d --%"
rl '"five_hour":{"used_percentage":10,"resets_at":"later"}'
raw_is 'a non-numeric resets_at, label and percentage only' "$E$NOCTX · cache - · misses - · $(seg 32 '5h 10%') · 7d --%"
rl '"five_hour":{"used_percentage":10,"resets_at":1e300}'
raw_is 'error: a resets_at too large for a time: label and percentage only' "$E$NOCTX · cache - · misses - · $(seg 32 '5h 10%') · 7d --%"
rl '"five_hour":{"used_percentage":10,"resets_at":-1e300}'
raw_is 'error: a resets_at too small for a time: label and percentage only' "$E$NOCTX · cache - · misses - · $(seg 32 '5h 10%') · 7d --%"
rl '"five_hour":{"used_percentage":"x","resets_at":1794610800}'
raw_is 'error: a non-numeric used_percentage: the rate-limit window is treated as absent' "$E$NOCTX · $P"

# --- Rate limits come only from the run's own input. A rate-limit window seen by an earlier run, still before its
# resets_at, is not shown by a later run (any session) whose input lacks it. 4102444800 = 2100-01-01 00:00 UTC, a
# Friday.
FUTURE=4102444800
sl "{\"session_id\":\"s1\",\"rate_limits\":{\"five_hour\":{\"used_percentage\":63,\"resets_at\":$FUTURE},\"seven_day\":{\"used_percentage\":80,\"resets_at\":$FUTURE}}}"
raw_is 'rate limits in the input are drawn, not faint' "$E$NOCTX · cache - · misses - · $(seg 32 "5h 63% 00:00") · $(seg 33 "7d 80% Fri 00:00")"
again '{"session_id":"s2"}'
raw_is 'a later run without rate_limits shows the 5h and 7d placeholders' "$E$NOCTX · $P"

# --- Placeholders. A segment whose value is missing shows an uncoloured placeholder, so the line keeps one shape.
sl "{$OPUS,$HIGH,$CW}"
raw_is 'no prompt_cache and no rate_limits: four uncoloured placeholders' \
  "${E}Opus 5.5 ● high · $(seg 32 '84k/1M 8%') · cache - · misses - · 5h --% · 7d --%"
sl "{$CW}"
raw_is 'no left part: the same right side alone' "$E$(seg 32 '84k/1M 8%') · cache - · misses - · 5h --% · 7d --%"

sl "{$CW,\"prompt_cache\":{\"caching_observed\":false,\"misses\":2}}"
text_is 'caching not observed: cache and misses placeholders, misses ignored' "84k/1M 8% · $P"
sl "{$CW,\"prompt_cache\":{\"caching_observed\":true,\"warm\":true,\"ttl\":\"1h\",\"expires_at\":$(($(date +%s) + 2010))}}"
raw_is 'no misses: cache 34m green, the misses placeholder' \
  "$E$(seg 32 '84k/1M 8%') · $(seg 32 'cache 34m') · misses - · 5h --% · 7d --%"
sl "{$CW,\"prompt_cache\":{\"caching_observed\":true,\"warm\":false,\"misses\":0}}"
text_is 'caching observed, cold, 0 misses: both shown' '84k/1M 8% · cache cold · misses 0 · 5h --% · 7d --%'
sl "{$CW,\"rate_limits\":{\"five_hour\":{\"used_percentage\":10.7,\"resets_at\":1794610800}}}"
text_is '5h alone: the 7d placeholder' '84k/1M 8% · cache - · misses - · 5h 10% 23:00 · 7d --%'
sl "{$CW,\"rate_limits\":{\"five_hour\":{\"used_percentage\":\"x\"},\"seven_day\":{\"used_percentage\":42}}}"
text_is 'an unusable 5h: the 5h placeholder, 7d shown' '84k/1M 8% · cache - · misses - · 5h --% · 7d 42%'

# sp <n>: n spaces.
sp() { printf "%${1}s" ''; }
# Left part "Opus 5.5 ◐ medium" (17 columns), right side "84k/1M 8% · <P>" (48 columns).
sl "{$OPUS,\"effort\":{\"level\":\"medium\"},$CW}" COLUMNS=72
text_is 'COLUMNS=72: a gap of 3 joins with " · ", 68 columns' "Opus 5.5 ◐ medium · 84k/1M 8% · $P"
sl "{$OPUS,\"effort\":{\"level\":\"medium\"},$CW}" COLUMNS=71
text_is 'COLUMNS=71: the 7d placeholder drops, 11 spaces, 67 columns' \
  "Opus 5.5 ◐ medium$(sp 11)84k/1M 8% · cache - · misses - · 5h --%"

# Placeholders drop before real values, from the right; the segments kept stay in order. Caching not observed, live 5h
# and 7d: the right side "84k/1M 8% · cache - · misses - · 5h 10% 23:00 · 7d 42% Wed 04:00" is 64 columns, and
# COLUMNS - 4 - 17 are free for it.
MIXED_IN="{$OPUS,\"effort\":{\"level\":\"medium\"},$CW,\"prompt_cache\":{\"caching_observed\":false},
 \"rate_limits\":{\"five_hour\":{\"used_percentage\":10.7,\"resets_at\":1794610800},
  \"seven_day\":{\"used_percentage\":42,\"resets_at\":1794974400}}}"
sl "$MIXED_IN" COLUMNS=81
text_is 'COLUMNS=81: the misses placeholder drops first, 7 spaces' \
  "Opus 5.5 ◐ medium$(sp 7)84k/1M 8% · cache - · 5h 10% 23:00 · 7d 42% Wed 04:00"
sl "$MIXED_IN" COLUMNS=71
text_is 'COLUMNS=71: the cache placeholder drops next, 7 spaces' \
  "Opus 5.5 ◐ medium$(sp 7)84k/1M 8% · 5h 10% 23:00 · 7d 42% Wed 04:00"
sl "$MIXED_IN" COLUMNS=60
text_is 'COLUMNS=60: then real values drop from the right, 15 spaces' \
  "Opus 5.5 ◐ medium$(sp 15)84k/1M 8% · 5h 10% 23:00"

# --- Layout. The full input: left part "Opus 5.5 ◐ medium" (17 columns), and the right side
# "84k/1M 8% · cache 4m · misses 0 · 5h 10% 23:00 · 7d 42% Wed 04:00" (65 columns). The right side ends 4 columns
# before COLUMNS; a gap of 3 or fewer joins the two sides with " · ".
FULL_IN="{\"model\":{\"id\":\"claude-opus-5-5\"},\"effort\":{\"level\":\"medium\"},$CW,
 \"prompt_cache\":{\"caching_observed\":true,\"warm\":true,\"ttl\":\"5m\",\"expires_at\":$(($(date +%s) + 210)),\"misses\":0},
 \"rate_limits\":{\"five_hour\":{\"used_percentage\":10.7,\"resets_at\":1794610800},
  \"seven_day\":{\"used_percentage\":42,\"resets_at\":1794974400}}}"
LEFT='Opus 5.5 ◐ medium'
RIGHT='84k/1M 8% · cache 4m · misses 0 · 5h 10% 23:00 · 7d 42% Wed 04:00'

sl "$FULL_IN"
text_is 'without COLUMNS, the left part, " · " and the right side' "$LEFT · $RIGHT"
sl "$FULL_IN" COLUMNS=120
text_is 'COLUMNS=120: 34 spaces, 116 columns' "$LEFT$(sp 34)$RIGHT"
starts_reset 'the padded line still begins with a colour reset'
sl "$FULL_IN" COLUMNS=90
text_is 'COLUMNS=90: 4 spaces, 86 columns' "$LEFT$(sp 4)$RIGHT"
sl "$FULL_IN" COLUMNS=89
text_is 'COLUMNS=89: a gap of 3 joins with " · ", 85 columns' "$LEFT · $RIGHT"
sl "$FULL_IN" COLUMNS=
text_is 'error: an empty COLUMNS is the unpadded layout' "$LEFT · $RIGHT"
sl "$FULL_IN" COLUMNS=wide
text_is 'error: a non-numeric COLUMNS is the unpadded layout' "$LEFT · $RIGHT"
sl "$FULL_IN" COLUMNS=12a
text_is 'error: a partly numeric COLUMNS is the unpadded layout' "$LEFT · $RIGHT"

# --- Narrow terminal. Each segment has one form. When the right side does not fit, segments drop from the right (7d,
# 5h, misses, cache) until it fits; the left part and context are never dropped. Fits: with a left part, a gap of 3 or
# more; without one, a padding of 0 or more. Without 7d the right side is 46 columns, without 5h 31, without misses
# 20, context alone 9; the space for it is COLUMNS - 4 - 17.
sl "$FULL_IN" COLUMNS=88
text_is 'COLUMNS=88: a gap of 2 is too small, 7d drops, 21 spaces, 84 columns' "$LEFT$(sp 21)84k/1M 8% · cache 4m · misses 0 · 5h 10% 23:00"
sl "$FULL_IN" COLUMNS=77
text_is 'COLUMNS=77: 7d drops, 10 spaces, 73 columns' "$LEFT$(sp 10)84k/1M 8% · cache 4m · misses 0 · 5h 10% 23:00"
sl "$FULL_IN" COLUMNS=57
text_is 'COLUMNS=57: 5h drops next, 5 spaces, 53 columns' "$LEFT$(sp 5)84k/1M 8% · cache 4m · misses 0"
sl "$FULL_IN" COLUMNS=47
text_is 'COLUMNS=47: misses drop next, 6 spaces, 43 columns' "$LEFT$(sp 6)84k/1M 8% · cache 4m"
sl "$FULL_IN" COLUMNS=37
text_is 'COLUMNS=37: cache drops last, 7 spaces, 33 columns' "$LEFT$(sp 7)84k/1M 8%"
sl "$FULL_IN" COLUMNS=32
text_is 'COLUMNS=32: not even context fits, left part and context joined, 29 columns' "$LEFT · 84k/1M 8%"
sl "$FULL_IN" COLUMNS=5
text_is 'COLUMNS=5: still the left part and context, nothing cut' "$LEFT · 84k/1M 8%"

# --- No left part: nothing to join; the right side alone, padded by 0 or more.
NOLEFT_IN=$(printf '%s' "$FULL_IN" | sed 's/"model":{"id":"claude-opus-5-5"},//')
sl "$NOLEFT_IN" COLUMNS=120
text_is 'no left part, COLUMNS=120: 51 spaces, then the right side' "$(sp 51)$RIGHT"
sl "$NOLEFT_IN" COLUMNS=69
text_is 'no left part, COLUMNS=69: the right side with no padding and no " · "' "$RIGHT"
sl "$NOLEFT_IN" COLUMNS=68
text_is 'no left part, COLUMNS=68: 7d drops, 18 spaces, 64 columns' "$(sp 18)84k/1M 8% · cache 4m · misses 0 · 5h 10% 23:00"

# --- The layout counts the trimmed display_name. The full input with display_name "  Opus GW  " (7 columns once
# trimmed) and no effort: 100 - 4 - 7 - 65 = 24 spaces.
GW_IN="{\"model\":{\"id\":\"my-gateway-opus\",\"display_name\":\"  Opus GW  \"},$CW,
 \"prompt_cache\":{\"caching_observed\":true,\"warm\":true,\"ttl\":\"5m\",\"expires_at\":$(($(date +%s) + 210)),\"misses\":0},
 \"rate_limits\":{\"five_hour\":{\"used_percentage\":10.7,\"resets_at\":1794610800},
  \"seven_day\":{\"used_percentage\":42,\"resets_at\":1794974400}}}"
sl "$GW_IN" COLUMNS=100
text_is 'COLUMNS=100: the trimmed display_name, 24 spaces, 96 columns' "Opus GW$(sp 24)$RIGHT"

# --- Every run is current. A run for the same session_id right after another (well within the 15 s for which the
# removed render cache reused a line) with another model shows its own model: nothing from an earlier run is reused.
sess() { # <session_id> <tokens used>: the sample input's model and effort with that usage
  printf '{"session_id":"%s","model":{"id":"claude-opus-5-5"},"effort":{"level":"medium"},"context_window":{"context_window_size":1000000,"current_usage":{"input_tokens":%s}}}' "$1" "$2"
}
sl "{\"session_id\":\"abc\",\"model\":{\"id\":\"claude-opus-5-5\"},\"effort\":{\"level\":\"medium\"},$CW}"
again "{\"session_id\":\"abc\",\"model\":{\"id\":\"claude-sonnet-5-5\"},\"effort\":{\"level\":\"medium\"},$CW}"
text_is 'a second run for the same session shows its own model' "Sonnet 5.5 ◐ medium · 84k/1M 8% · $P"

# --- The script writes no files. A run with a session_id and rate limits leaves its scratch directory, and the empty
# cache directory in it, as they were: claude-statusline/ is not created.
mkdir -p "$(next_dir)/cache"
sl "{\"session_id\":\"s1\",$OPUS,$CW,\"rate_limits\":{\"five_hour\":{\"used_percentage\":63,\"resets_at\":$FUTURE}}}"
wrote_nothing 'a run writes nothing in its scratch directory or under XDG_CACHE_HOME'

# Files the old script left behind are neither read nor changed: the saved 63% five_hour rate-limit window (resetting
# in an hour) and this session's render saved 1 s ago (showing 84k) make no difference to a run with 150,000 used.
put cache/claude-statusline/rate-limits.json \
  "$(printf '{"five_hour":{"used_percentage":63,"resets_at":%s}}\n' "$(($(date +%s) + 3600))")"
put cache/claude-statusline/s1.render \
  "$(printf 'statusline-render 1 %s\nL\037\03717\03717\037%s\037%s\nS\03732\03712\0376\03784k/1000k 8%%\03784k 8%%\n' \
    "$(($(date +%s) - 1))" "$LEFT" "$LEFT")"
sl "$(sess s1 150000)"
text_is 'error: leftover files: the line is computed from the input alone' "$LEFT · 150k/1M 15% · $P"
wrote_nothing 'error: leftover files: both are left as they were'

# --- Errors: session_id, the cache directory
sl '{"model":{"id":"claude-opus-5-5"},"effort":{"level":"medium"},"context_window":{"context_window_size":1000000,"current_usage":{"input_tokens":84000}}}'
text_is 'error: no session_id: the line is unaffected' "$LEFT · 84k/1M 8% · $P"
again "$(sess ../x 84000)"
text_is 'error: a session_id with other characters: the line is unaffected' "$LEFT · 84k/1M 8% · $P"

if [ "$(id -u)" -ne 0 ]; then
  mkdir -p "$(next_dir)/ro"
  chmod 555 "$(next_dir)/ro"
  sl "$(sess s1 84000)" XDG_CACHE_HOME="$(next_dir)/ro/cache"
  rc_is 'error: an unwritable cache directory: exit 0' 0
  text_is 'error: an unwritable cache directory: the line is unaffected' "$LEFT · 84k/1M 8% · $P"
  ok 'error: an unwritable cache directory: nothing is saved' [ ! -e "$D/ro/cache" ]
  ok 'error: an unwritable cache directory: nothing on stderr' [ ! -s "$T/err" ]
  chmod 755 "$D/ro"
else
  printf 'SKIP: the unwritable cache directory case needs a non-root user\n'
fi

# --- Invariants: one jq per run, never git. Shims count the calls.
mkdir -p "$T/shim"
REALJQ=$(command -v jq)
printf '#!/bin/sh\necho jq >>"%s/calls"\nexec "%s" "$@"\n' "$T" "$REALJQ" >"$T/shim/jq"
printf '#!/bin/sh\necho git >>"%s/calls"\nexit 1\n' "$T" >"$T/shim/git"
chmod 755 "$T/shim/jq" "$T/shim/git"
: >"$T/calls"
sl "$(sess s1 84000)" PATH="$T/shim:$PATH"
ok 'invariant: a run calls jq exactly once' [ "$(grep -c '^jq$' "$T/calls")" -eq 1 ]
: >"$T/calls"
again "$(sess s1 84000)" PATH="$T/shim:$PATH"
ok 'invariant: a second run for the same session also calls jq exactly once' [ "$(grep -c '^jq$' "$T/calls")" -eq 1 ]
: >"$T/calls"
sl "$FULL_IN" PATH="$T/shim:$PATH" COLUMNS=60
ok 'invariant: no run calls git' [ "$(grep -c '^git$' "$T/calls")" -eq 0 ]
one_line 'invariant: a narrow run prints one line'

# --- Invariants: the settings sources. A run with user settings reads them in its one jq call, shows only their
# auto-compact window, and writes nothing under its working, config or cache directory.
put_user '{"env":{"SECRET":"s3cr3t"},"modelSettings":{"claude-opus-5-5":{"autoCompactWindow":220000}}}'
mkdir -p "$(next_dir)/cache"
: >"$T/calls"
sl "{$OPUS,$HIGH,$CW}" PATH="$T/shim:$PATH"
text_is 'invariant: user settings with an env block: the auto-compact window is shown' "Opus 5.5 ● high · 84k/220k 38% · $P"
ok 'invariant: a run with user settings calls jq exactly once' [ "$(grep -c '^jq$' "$T/calls")" -eq 1 ]
ok 'invariant: nothing from the settings file but the auto-compact window reaches stdout or stderr' \
  sh -c '! grep -q s3cr3t "$1" "$2"' - "$T/out" "$T/err"
wrote_nothing 'invariant: a run with user settings writes nothing'

# Settings files in the working directory change nothing; nor does a working directory that cannot be read.
put .claude/settings.json '{"autoCompactWindow":300000}'
put .claude/settings.local.json '{"autoCompactWindow":400000}'
sl "{$OPUS,$HIGH,$CW}"
text_is 'invariant: settings files in the working directory are not read' "Opus 5.5 ● high · 84k/1M 8% · $P"
if [ "$(id -u)" -ne 0 ]; then
  put_user "$W220"
  put .claude/settings.json '{"autoCompactWindow":300000}'
  chmod 311 "$(next_dir)"
  sl "{$OPUS,$HIGH,$CW}"
  chmod 755 "$D"
  rc_is 'error: a working directory that cannot be read: exit 0' 0
  text_is 'error: a working directory that cannot be read: the line is unaffected' "Opus 5.5 ● high · 84k/220k 38% · $P"
  ok 'error: a working directory that cannot be read: nothing on stderr' [ ! -s "$T/err" ]
else
  printf 'SKIP: the unreadable working directory case needs a non-root user\n'
fi

# Errors: the user settings vanish between the script's check and jq opening them, as when Claude Code rewrites the
# file. The shim deletes the file, then runs the real jq.
mkdir -p "$T/racy"
printf '#!/bin/sh\nrm -f "$CLAUDE_CONFIG_DIR/settings.json"\nexec "%s" "$@"\n' "$REALJQ" >"$T/racy/jq"
chmod 755 "$T/racy/jq"
put_user "$W220"
sl "{$OPUS,$HIGH,$CW}" PATH="$T/racy:$PATH"
no_window 'error: the user settings vanish before jq opens them'

# A 10,050-character display_name still prints.
LONG=$(printf '%10050s' '' | tr ' ' a)
sl "{\"model\":{\"id\":\"gw\",\"display_name\":\"$LONG\"},$CW}"
rc_is 'a 10,050-character display_name: exit 0' 0
text_is 'a 10,050-character display_name: the line is printed' "$LONG · 84k/1M 8% · $P"

finish
