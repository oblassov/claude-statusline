#!/bin/sh
# statusline: the script run as Claude Code runs it, with the status JSON on stdin. Observed: stdout, stderr,
# the exit status, and that nothing is written under $XDG_CACHE_HOME. Every run gets TZ=UTC and LC_ALL=C (so
# reset times use English day names), no COLUMNS unless the case sets one, and a fresh cache directory.
. "$(dirname "$0")/lib.sh"

have jq || {
  printf 'SKIP: jq is not installed\n'
  finish
}

SL=$ROOT/statusline
SH=$(command -v sh)
ESC=$(printf '\033')
c=0

# sl <json> [VAR=value...]: run the status line with a fresh cache directory; stdout in $T/out, its exit status
# in $rc. sl_in <cache dir> <json> [VAR=value...]: the same with a given cache directory, shared between runs.
sl() {
  c=$((c + 1))
  sl_in "$T/cache$c" "$@"
}
sl_in() {
  _xc=$1
  _in=$2
  shift 2
  printf '%s' "$_in" | env -u COLUMNS XDG_CACHE_HOME="$_xc" TZ=UTC LC_ALL=C "$@" "$SH" "$SL" >"$T/out" 2>"$T/err"
  rc=$?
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

# B1: Opus 5.5 at effort medium, 8500 + 5000 + 70500 = 84,000 used (output tokens never count) of 1,000,000.
B1='{"model":{"id":"claude-opus-5-5"},"effort":{"level":"medium"},
 "context_window":{"context_window_size":1000000,"current_usage":{"input_tokens":8500,
 "cache_creation_input_tokens":5000,"cache_read_input_tokens":70500,"output_tokens":1200}}}'

# --- Behaviour 1: the thinnest path, input to line
sl "$B1"
rc_is 'B1: exits 0' 0
one_line 'B1: prints exactly one line'
starts_reset 'B1: the line begins with a colour reset'
text_is 'B1: model, effort and context' 'Opus 5.5 ◐ medium · 84k/1000k 8%'

# --- Error handling: no jq, input that is not a JSON object
# The script runs no program but jq, so an empty PATH directory is enough.
mkdir -p "$T/nojq"
sl "$B1" PATH="$T/nojq"
silent 'without jq on PATH: nothing printed, exit 0'
sl '{ broken'
silent 'invalid JSON: nothing printed, exit 0'
sl '[]'
silent 'a JSON array: nothing printed, exit 0'
sl ''
silent 'empty stdin: nothing printed, exit 0'
sl "$B1 {\"model\":{\"id\":\"claude-sonnet-5-5\"}}"
text_is 'error: several JSON values: only the first is used' 'Opus 5.5 ◐ medium · 84k/1000k 8%'
# A NUL byte cannot sit in a shell string, so this run pipes it in directly.
printf '%s\000' "$B1" | env -u COLUMNS XDG_CACHE_HOME="$T/nul" TZ=UTC LC_ALL=C "$SH" "$SL" >"$T/out" 2>"$T/err"
text_is 'error: a NUL byte after the input: the line is unaffected' 'Opus 5.5 ◐ medium · 84k/1000k 8%'
ok 'error: a NUL byte after the input: nothing on stderr' [ ! -s "$T/err" ]

# --- Behaviours 2, 3, 4, 4a: the left part. Every case has the same context, 84,000 of 1,000,000.
CW='"context_window":{"context_window_size":1000000,"current_usage":{"input_tokens":84000}}'
OPUS='"model":{"id":"claude-opus-5-5","display_name":"Opus 5.5 (1M context)"}'

sl "{$OPUS,\"effort\":{\"level\":\"low\"},$CW}"
text_is 'B2: low' 'Opus 5.5 ○ low · 84k/1000k 8%'
sl "{$OPUS,\"effort\":{\"level\":\"medium\"},$CW}"
text_is 'B2: medium' 'Opus 5.5 ◐ medium · 84k/1000k 8%'
sl "{$OPUS,\"effort\":{\"level\":\"high\"},$CW}"
text_is 'B2: high' 'Opus 5.5 ● high · 84k/1000k 8%'
sl "{$OPUS,\"effort\":{\"level\":\"xhigh\"},$CW}"
text_is 'B2: xhigh' 'Opus 5.5 ◉ xhigh · 84k/1000k 8%'
sl "{$OPUS,\"effort\":{\"level\":\"max\"},$CW}"
text_is 'B2: max' 'Opus 5.5 ◈ max · 84k/1000k 8%'
sl "{$OPUS,\"effort\":{\"level\":\"ultra\"},$CW}"
text_is 'B2: an unknown level shows its word without a sign' 'Opus 5.5 ultra · 84k/1000k 8%'
sl "{$OPUS,$CW}"
text_is 'B2: no effort field shows the model alone' 'Opus 5.5 · 84k/1000k 8%'
sl "{$OPUS,\"effort\":{\"level\":5},$CW}"
text_is 'error: a non-string effort level is treated as absent' 'Opus 5.5 · 84k/1000k 8%'
sl "{$OPUS,\"effort\":{\"level\":\"\"},$CW}"
text_is 'error: an empty effort level is treated as absent' 'Opus 5.5 · 84k/1000k 8%'
sl "{$OPUS,\"effort\":{\"level\":\"  \"},$CW}"
text_is 'error: a blank effort level is treated as absent' 'Opus 5.5 · 84k/1000k 8%'

sl "{\"model\":{\"id\":\"claude-haiku-4-5-20251001\"},$CW}"
text_is 'B3: a dated ID drops its date' 'Haiku 4.5 · 84k/1000k 8%'
sl "{\"model\":{\"id\":\"claude-sonnet-4-6[1m]\"},$CW}"
text_is 'B3: a [1m] ID drops the suffix' 'Sonnet 4.6 · 84k/1000k 8%'
sl "{\"model\":{\"id\":\"us.anthropic.claude-opus-4-8\"},$CW}"
text_is 'B3: a provider prefix is dropped' 'Opus 4.8 · 84k/1000k 8%'
sl "{\"model\":{\"id\":\"claude-opus-5\"},$CW}"
text_is 'B3: a major version alone' 'Opus 5 · 84k/1000k 8%'
sl "{\"model\":{\"id\":\"claude-fable-5-2\"},$CW}"
text_is 'B3: Fable' 'Fable 5.2 · 84k/1000k 8%'

sl "{\"model\":{\"id\":\"my-gateway-opus\",\"display_name\":\"Opus via Gateway\"},$CW}"
text_is 'B4: an ID outside the rule shows display_name' 'Opus via Gateway · 84k/1000k 8%'
sl "{\"model\":{\"id\":\"claude-3-5-sonnet-20241022\",\"display_name\":\"Claude 3.5 Sonnet\"},$CW}"
text_is 'B4: an old-style ID shows display_name' 'Claude 3.5 Sonnet · 84k/1000k 8%'
sl "{\"model\":{\"id\":\"my-gateway-opus\",\"display_name\":\"Opus\\tvia\\nGateway\"},$CW}"
text_is 'B4: control characters in display_name become spaces' 'Opus via Gateway · 84k/1000k 8%'
sl "{\"model\":{\"id\":\"gw\",\"display_name\":\"\"},$CW}"
text_is 'error: an empty display_name: no left part' '84k/1000k 8%'
sl "{\"model\":{\"id\":\"gw\",\"display_name\":\"  \"},$CW}"
text_is 'error: a blank display_name: no left part' '84k/1000k 8%'
sl "{\"model\":{\"id\":\"gw\",\"display_name\":\"\\n\"},$CW}"
text_is 'error: a display_name of control characters only: no left part' '84k/1000k 8%'
sl "{\"model\":{\"id\":\"my-gateway-opus\"},\"effort\":{\"level\":\"medium\"},$CW}"
text_is 'B4: no usable model: no left part, effort included' '84k/1000k 8%'
sl "{\"effort\":{\"level\":\"medium\"},$CW}"
text_is 'B4: no model at all: no left part' '84k/1000k 8%'

sl "{\"model\":{\"id\":\"claude-fable-5-2\"},\"effort\":{\"level\":\"low\"},$CW}"
raw_starts 'B4a: the whole Fable left part is orange' "${ESC}[0m${ESC}[38;5;208mFable 5.2 ○ low${ESC}[0m · "
sl "{\"model\":{\"id\":\"us.anthropic.claude-fable-5-2\"},$CW}"
raw_starts 'B4a: a prefixed Fable ID is orange' "${ESC}[0m${ESC}[38;5;208mFable 5.2${ESC}[0m · "
sl "{\"model\":{\"id\":\"gw-x\",\"display_name\":\"Fable via Gateway\"},$CW}"
raw_starts 'B4a: a display_name containing fable is orange' "${ESC}[0m${ESC}[38;5;208mFable via Gateway${ESC}[0m · "
sl "{$OPUS,\"effort\":{\"level\":\"medium\"},$CW}"
raw_starts 'B4a: an Opus left part has no colour' "${ESC}[0mOpus 5.5 ◐ medium · "

# --- Decision 27: Bedrock and Vertex model IDs. Each ID is also its display_name, as Claude Code may send it.
HIGH='"effort":{"level":"high"}'
idn() { # <model.id>: the ID as both model.id and display_name, effort high, the usual context
  sl "{\"model\":{\"id\":\"$1\",\"display_name\":\"$1\"},$HIGH,$CW}"
}
idn anthropic.claude-opus-4-6-v1
text_is 'Decision 27: a Bedrock ID shows the short name' 'Opus 4.6 ● high · 84k/1000k 8%'
idn global.anthropic.claude-sonnet-4-5-20250929-v1:0
text_is 'Decision 27: a Bedrock ID with a date and -v1:0' 'Sonnet 4.5 ● high · 84k/1000k 8%'
idn us.anthropic.claude-opus-4-8-v1:0
text_is 'Decision 27: a Bedrock ID with -v1:0' 'Opus 4.8 ● high · 84k/1000k 8%'
idn anthropic.claude-3-5-sonnet-20241022-v2:0
text_is 'Decision 27: an old-style Bedrock ID shows display_name' 'anthropic.claude-3-5-sonnet-20241022-v2:0 ● high · 84k/1000k 8%'
idn arn:aws:bedrock:us-east-1:123456789012:inference-profile/us.anthropic.claude-opus-4-8-v1:0
text_is 'Decision 27: an inference-profile ARN' 'Opus 4.8 ● high · 84k/1000k 8%'
idn claude-sonnet-4-5@20250929
text_is 'Decision 27: a Vertex ID with @date' 'Sonnet 4.5 ● high · 84k/1000k 8%'
idn claude-opus-5@20261001
text_is 'Decision 27: a Vertex ID with a major version alone' 'Opus 5 ● high · 84k/1000k 8%'
idn 'us.anthropic.claude-opus-4-8-v1:0[1m]'
text_is 'Decision 27: a Bedrock ending followed by [1m]' 'Opus 4.8 ● high · 84k/1000k 8%'
for id in claude-opus-4-8@default claude-opus-4-8-vintage claude-opus-4-8@2025 claude-opus-4-8-v1:0:2 claude-opus-4-8-v; do
  sl "{\"model\":{\"id\":\"$id\",\"display_name\":\"Opus GW\"},$HIGH,$CW}"
  text_is "Decision 27: any other ending shows display_name: $id" 'Opus GW ● high · 84k/1000k 8%'
done
idn us.anthropic.claude-fable-5-2-v1:0
raw_starts 'Decision 27: a Bedrock Fable ID shows the short name, all orange' "${ESC}[0m${ESC}[38;5;208mFable 5.2 ● high${ESC}[0m · "

# --- Decision 27: effort levels in another case or with surrounding spaces.
lvl() { # <effort.level as a JSON string literal>: Opus 5.5 at that level, the usual context
  sl "{$OPUS,\"effort\":{\"level\":$1},$CW}"
}
lvl '" high "'
text_is 'Decision 27: a level with surrounding spaces is trimmed and gets its sign' 'Opus 5.5 ● high · 84k/1000k 8%'
lvl '"High"'
text_is 'Decision 27: a known level in another case: High' 'Opus 5.5 ● high · 84k/1000k 8%'
lvl '"HIGH"'
text_is 'Decision 27: a known level in another case: HIGH' 'Opus 5.5 ● high · 84k/1000k 8%'
lvl '"LOW"'
text_is 'Decision 27: a known level in another case: LOW' 'Opus 5.5 ○ low · 84k/1000k 8%'
lvl '"Medium"'
text_is 'Decision 27: a known level in another case: Medium' 'Opus 5.5 ◐ medium · 84k/1000k 8%'
lvl '" XHigh"'
text_is 'Decision 27: a known level in another case: " XHigh"' 'Opus 5.5 ◉ xhigh · 84k/1000k 8%'
lvl '"MAX "'
text_is 'Decision 27: a known level in another case: "MAX "' 'Opus 5.5 ◈ max · 84k/1000k 8%'
lvl '" Ultra "'
text_is 'Decision 27: an unknown level is trimmed and keeps its case' 'Opus 5.5 Ultra · 84k/1000k 8%'
lvl '"x high"'
text_is 'Decision 27: spaces inside a level are kept: an unknown level' 'Opus 5.5 x high · 84k/1000k 8%'
lvl '"high\n"'
text_is 'Decision 27: a control character becomes a space, then is trimmed' 'Opus 5.5 ● high · 84k/1000k 8%'
lvl '"\n"'
text_is 'error (Decision 27): a level blank after cleaning is treated as absent' 'Opus 5.5 · 84k/1000k 8%'

# --- Decision 27: display_name loses its surrounding spaces, by the same rule as effort.
dn() { # <display_name as a JSON string literal>: an ID outside the rule, no effort, no context_window
  sl "{\"model\":{\"id\":\"my-gateway-opus\",\"display_name\":$1}}"
}
dn '"  Opus GW  "'
text_is 'Decision 27: display_name is trimmed' 'Opus GW · -/- --%'
dn '"Opus  GW"'
text_is 'Decision 27: spaces inside display_name are kept' 'Opus  GW · -/- --%'
dn '"\tOpus GW\n"'
text_is 'Decision 27: control characters in display_name become spaces, then are trimmed' 'Opus GW · -/- --%'
sl "{\"model\":{\"id\":5,\"display_name\":\"Opus GW\"},$CW}"
text_is 'error (Decision 27): a non-string model.id shows display_name' 'Opus GW · 84k/1000k 8%'

# --- Behaviours 5, 6: the context segment. No model, so the line is the segment alone, after the reset.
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

ctx '{"context_window_size":1000000,"current_usage":{"input_tokens":101999}}'
raw_is 'B5: 101,999 is green' "${G}101k/1000k 10%$E"
ctx '{"context_window_size":1000000,"current_usage":{"input_tokens":102000}}'
raw_is 'B5: 102,000 is yellow' "${Y}102k/1000k 10%$E"
ctx '{"context_window_size":1000000,"current_usage":{"input_tokens":203999}}'
raw_is 'B5: 203,999 is yellow' "${Y}203k/1000k 20%$E"
ctx '{"context_window_size":1000000,"current_usage":{"input_tokens":204000}}'
raw_is 'B5: 204,000 is red' "${R}204k/1000k 20%$E"
ctx '{"context_window_size":1000000,"current_usage":{"input_tokens":1000,"cache_creation_input_tokens":1000,"cache_read_input_tokens":100000,"output_tokens":50000}}'
raw_is 'B5: the three input counts are summed, output tokens are not' "${Y}102k/1000k 10%$E"
ctx '{"context_window_size":200000,"current_usage":{"input_tokens":199999}}'
raw_is 'B5: 199,999 of 200,000 is 99%, yellow' "${Y}199k/200k 99%$E"

ctx '{"context_window_size":1000000,"current_usage":null}'
raw_is 'B6: no usage yet shows the window' "${G}-/1000k --%$E"
ctx '{"current_usage":null}'
raw_is 'B6: no usage and no size' "${G}-/- --%$E"
sl '{}'
raw_is 'B6: no context_window at all' "${G}-/- --%$E"
ctx '{"current_usage":{"input_tokens":84000}}'
raw_is 'B6 (Decision 19): usage without a size shows no numbers' "${G}-/- --%$E"
for u in '{}' '{"output_tokens":1200}' '{"input_tokens":"x"}'; do
  ctx "{\"context_window_size\":1000000,\"current_usage\":$u}"
  raw_is "Decision 27: a usage object without counts is no usage: $u" "${G}-/1000k --%$E"
done
ctx '{"context_window_size":1000000,"current_usage":{"input_tokens":5000,"cache_read_input_tokens":"x"}}'
raw_is 'Decision 27: one numeric count is enough for a sum' "${G}5k/1000k 0%$E"
ctx '{"context_window_size":1000000,"current_usage":{"input_tokens":0}}'
raw_is 'Decision 27: a numeric 0 is a real zero' "${G}0k/1000k 0%$E"
ctx '{"current_usage":{}}'
raw_is 'Decision 27: a usage object without counts and no size' "${G}-/- --%$E"
ctx '{"context_window_size":1000000,"current_usage":5}'
raw_is 'error (Decision 27): a numeric usage is no usage' "${G}-/1000k --%$E"

ctx '{"context_window_size":"big","current_usage":{"input_tokens":84000}}'
raw_is 'error: a non-numeric size is treated as absent' "${G}-/- --%$E"
ctx '{"context_window_size":0,"current_usage":{"input_tokens":84000}}'
raw_is 'error: a size of 0 is not usable' "${G}-/- --%$E"
ctx '{"context_window_size":1000000,"current_usage":"lots"}'
raw_is 'error: a non-object usage is treated as no usage' "${G}-/1000k --%$E"
ctx '{"context_window_size":1000000,"current_usage":{"input_tokens":"x","cache_read_input_tokens":84000}}'
raw_is 'error: a non-numeric token count is left out of the sum' "${G}84k/1000k 8%$E"

# seg <sgr> <text>: one coloured segment as the script draws it.
seg() { printf '%s[%sm%s%s[0m' "$ESC" "$1" "$2" "$ESC"; }
NOCTX=$(seg 32 '-/- --%')

# --- Behaviours 7, 8, 9: prompt cache and misses. No model, no context: the line is "-/- --% · ...".
# The countdown is the minutes left, rounded up. 1h: yellow under 1800 s, red under 360 s. 5m: yellow under
# 150 s, red under 30 s. Each offset sits mid-minute (or, for 5m red, just under 30 s), so a slow run still sees
# the same minutes and colour.
pc() { # <prompt_cache members> [VAR=value...]
  _j=$1
  shift
  sl "{\"prompt_cache\":{$_j}}" "$@"
}
now=$(date +%s)

pc "\"caching_observed\":true,\"warm\":true,\"ttl\":\"1h\",\"expires_at\":$((now + 2010)),\"misses\":0"
raw_is 'B7: 1h, 2010 s left: 34m green' "$E$NOCTX · $(seg 32 'cache 34m') · $(seg 32 'misses 0')"
pc "\"caching_observed\":true,\"warm\":true,\"ttl\":\"1h\",\"expires_at\":$((now + 990)),\"misses\":0"
raw_is 'B7: 1h, 990 s left: 17m yellow' "$E$NOCTX · $(seg 33 'cache 17m') · $(seg 32 'misses 0')"
pc "\"caching_observed\":true,\"warm\":true,\"ttl\":\"1h\",\"expires_at\":$((now + 270)),\"misses\":0"
raw_is 'B7: 1h, 270 s left: 5m red' "$E$NOCTX · $(seg 31 'cache 5m') · $(seg 32 'misses 0')"
pc "\"caching_observed\":true,\"warm\":true,\"ttl\":\"5m\",\"expires_at\":$((now + 210)),\"misses\":0"
raw_is 'B7: 5m, 210 s left: 4m green' "$E$NOCTX · $(seg 32 'cache 4m') · $(seg 32 'misses 0')"
pc "\"caching_observed\":true,\"warm\":true,\"ttl\":\"5m\",\"expires_at\":$((now + 90)),\"misses\":0"
raw_is 'B7: 5m, 90 s left: 2m yellow' "$E$NOCTX · $(seg 33 'cache 2m') · $(seg 32 'misses 0')"
pc "\"caching_observed\":true,\"warm\":true,\"ttl\":\"5m\",\"expires_at\":$((now + 29)),\"misses\":0"
raw_is 'B7: 5m, 29 s left: 1m red' "$E$NOCTX · $(seg 31 'cache 1m') · $(seg 32 'misses 0')"
pc "\"caching_observed\":true,\"warm\":true,\"expires_at\":$((now + 90)),\"misses\":0"
raw_is 'B7: no ttl is treated as 5m (90 s left is yellow, not red)' "$E$NOCTX · $(seg 33 'cache 2m') · $(seg 32 'misses 0')"

pc "\"caching_observed\":true,\"warm\":false,\"ttl\":\"1h\",\"expires_at\":$((now + 2000)),\"misses\":0"
raw_is 'B8: not warm is cold, blue' "$E$NOCTX · $(seg 34 'cache cold') · $(seg 32 'misses 0')"
pc "\"caching_observed\":true,\"warm\":true,\"ttl\":\"1h\",\"expires_at\":$((now - 10)),\"misses\":0"
raw_is 'B8: expires_at in the past is cold' "$E$NOCTX · $(seg 34 'cache cold') · $(seg 32 'misses 0')"
pc '"caching_observed":true,"warm":true,"ttl":"1h","expires_at":null,"misses":0'
raw_is 'B8: expires_at null is cold' "$E$NOCTX · $(seg 34 'cache cold') · $(seg 32 'misses 0')"
pc '"caching_observed":true,"warm":true,"ttl":"1h","expires_at":"soon","misses":0'
raw_is 'error: a non-numeric expires_at is treated as absent: cold' "$E$NOCTX · $(seg 34 'cache cold') · $(seg 32 'misses 0')"
pc '"caching_observed":true,"warm":true,"ttl":"1h","expires_at":1e300,"misses":0'
raw_is 'error: an expires_at far beyond the TTL shows the TTL: 60m green' "$E$NOCTX · $(seg 32 'cache 60m') · $(seg 32 'misses 0')"
pc "\"caching_observed\":true,\"warm\":true,\"ttl\":\"5m\",\"expires_at\":$((now + 310)),\"misses\":0"
raw_is 'error: a local clock 10 s behind: 310 s left on a 5m cache shows 5m green' "$E$NOCTX · $(seg 32 'cache 5m') · $(seg 32 'misses 0')"

pc '"caching_observed":true,"warm":false,"misses":3'
raw_is 'B9: 3 misses yellow' "$E$NOCTX · $(seg 34 'cache cold') · $(seg 33 'misses 3')"
pc '"caching_observed":true,"warm":false,"misses":5'
raw_is 'B9: 5 misses yellow' "$E$NOCTX · $(seg 34 'cache cold') · $(seg 33 'misses 5')"
pc '"caching_observed":true,"warm":false,"misses":6'
raw_is 'B9: 6 misses red' "$E$NOCTX · $(seg 34 'cache cold') · $(seg 31 'misses 6')"
pc '"caching_observed":true,"warm":false,"misses":"x"'
raw_is 'error: non-numeric misses: no misses segment' "$E$NOCTX · $(seg 34 'cache cold')"
pc "\"caching_observed\":false,\"warm\":true,\"ttl\":\"1h\",\"expires_at\":$((now + 2000)),\"misses\":0"
raw_is 'B9: caching not observed: neither segment' "$E$NOCTX"
pc "\"caching_observed\":\"true\",\"warm\":true,\"ttl\":\"1h\",\"expires_at\":$((now + 2000)),\"misses\":0"
raw_is 'error: a non-boolean caching_observed: neither segment' "$E$NOCTX"

# --- Behaviour 10: rate limits (TZ=UTC). No model, no context: the line is "-/- --% · ...".
# 1794610800 = 2026-11-13 23:00 UTC; 1794974400 = 2026-11-18 04:00 UTC, a Wednesday.
# Green below 75%, yellow from 75%, red from 90%, on the percentage rounded down.
rl() { # <rate_limits members> [VAR=value...]
  _j=$1
  shift
  sl "{\"rate_limits\":{$_j}}" "$@"
}

rl '"five_hour":{"used_percentage":10.7,"resets_at":1794610800},"seven_day":{"used_percentage":42,"resets_at":1794974400}'
raw_is 'B10: 5h and 7d with their reset times' "$E$NOCTX · $(seg 32 '5h 10% 23:00') · $(seg 32 '7d 42% Wed 04:00')"
rl '"five_hour":{"used_percentage":74.9,"resets_at":1794610800}'
raw_is 'B10: 74.9 is 74%, green' "$E$NOCTX · $(seg 32 '5h 74% 23:00')"
rl '"five_hour":{"used_percentage":75,"resets_at":1794610800}'
raw_is 'B10: 75 is yellow' "$E$NOCTX · $(seg 33 '5h 75% 23:00')"
rl '"five_hour":{"used_percentage":89.9,"resets_at":1794610800}'
raw_is 'B10: 89.9 is 89%, yellow' "$E$NOCTX · $(seg 33 '5h 89% 23:00')"
rl '"seven_day":{"used_percentage":90,"resets_at":1794974400}'
raw_is 'B10: 90 is red' "$E$NOCTX · $(seg 31 '7d 90% Wed 04:00')"
rl '"five_hour":{"used_percentage":10}'
raw_is 'B10: without resets_at, label and percentage only' "$E$NOCTX · $(seg 32 '5h 10%')"
rl '"five_hour":{"used_percentage":10,"resets_at":"later"}'
raw_is 'B10: a non-numeric resets_at, label and percentage only' "$E$NOCTX · $(seg 32 '5h 10%')"
rl '"five_hour":{"used_percentage":10,"resets_at":1e300}'
raw_is 'error: a resets_at too large for a time: label and percentage only' "$E$NOCTX · $(seg 32 '5h 10%')"
rl '"five_hour":{"used_percentage":10,"resets_at":-1e300}'
raw_is 'error: a resets_at too small for a time: label and percentage only' "$E$NOCTX · $(seg 32 '5h 10%')"
rl '"five_hour":{"used_percentage":"x","resets_at":1794610800}'
raw_is 'error: a non-numeric used_percentage: the window is treated as absent' "$E$NOCTX"

# --- Behaviour 11: rate limits come only from the run's own input. A window seen by an earlier run, still before
# its resets_at, is not shown by a later run (any session) whose input lacks it. 4102444800 = 2100-01-01 00:00 UTC,
# a Friday.
FUTURE=4102444800
d=$T/shared1
sl_in "$d" "{\"session_id\":\"s1\",\"rate_limits\":{\"five_hour\":{\"used_percentage\":63,\"resets_at\":$FUTURE},\"seven_day\":{\"used_percentage\":80,\"resets_at\":$FUTURE}}}"
raw_is 'B11: windows in the input are drawn, not faint' "$E$NOCTX · $(seg 32 "5h 63% 00:00") · $(seg 33 "7d 80% Fri 00:00")"
sl_in "$d" '{"session_id":"s2"}'
raw_is 'B11: a later run without rate_limits shows no 5h and no 7d' "$E$NOCTX"

# --- Behaviours 12, 13, 14: layout. The full input: left part "Opus 5.5 ◐ medium" (17 columns), and the full
# form "84k/1000k 8% · cache 4m · misses 0 · 5h 10% 23:00 · 7d 42% Wed 04:00" (68 columns). The right side ends
# 4 columns before COLUMNS; a gap of 3 or fewer joins the two sides with " · ".
sp() { printf "%${1}s" ''; }
FULL_IN="{\"model\":{\"id\":\"claude-opus-5-5\"},\"effort\":{\"level\":\"medium\"},$CW,
 \"prompt_cache\":{\"caching_observed\":true,\"warm\":true,\"ttl\":\"5m\",\"expires_at\":$(($(date +%s) + 210)),\"misses\":0},
 \"rate_limits\":{\"five_hour\":{\"used_percentage\":10.7,\"resets_at\":1794610800},
  \"seven_day\":{\"used_percentage\":42,\"resets_at\":1794974400}}}"
LEFT='Opus 5.5 ◐ medium'
FULL='84k/1000k 8% · cache 4m · misses 0 · 5h 10% 23:00 · 7d 42% Wed 04:00'

sl "$FULL_IN"
text_is 'B12: without COLUMNS, left, " · " and the full form' "$LEFT · $FULL"
sl "$FULL_IN" COLUMNS=120
text_is 'B13: COLUMNS=120: 31 spaces, 116 columns' "$LEFT$(sp 31)$FULL"
starts_reset 'B13: the padded line still begins with a colour reset'
sl "$FULL_IN" COLUMNS=93
text_is 'B13: COLUMNS=93: 4 spaces, 89 columns' "$LEFT$(sp 4)$FULL"
sl "$FULL_IN" COLUMNS=92
text_is 'B14: COLUMNS=92: a gap of 3 joins with " · ", 88 columns' "$LEFT · $FULL"
sl "$FULL_IN" COLUMNS=
text_is 'error: an empty COLUMNS is the unpadded layout' "$LEFT · $FULL"
sl "$FULL_IN" COLUMNS=wide
text_is 'error: a non-numeric COLUMNS is the unpadded layout' "$LEFT · $FULL"
sl "$FULL_IN" COLUMNS=12a
text_is 'error: a partly numeric COLUMNS is the unpadded layout' "$LEFT · $FULL"

# --- Behaviours 15-18: narrow terminal. Each segment has one form. When the right side does not fit, segments
# drop from the right (7d, 5h, misses, cache) until it fits; the left part and context are never dropped. Fits:
# with a left part, a gap of 3 or more; without one, a padding of 0 or more. Without 7d the right side is 49
# columns, without 5h 34, without misses 23, context alone 12; the space for it is COLUMNS - 4 - 17.
sl "$FULL_IN" COLUMNS=91
text_is 'B15: COLUMNS=91: a gap of 2 is too small, 7d drops, 21 spaces, 87 columns' "$LEFT$(sp 21)84k/1000k 8% · cache 4m · misses 0 · 5h 10% 23:00"
sl "$FULL_IN" COLUMNS=80
text_is 'B16: COLUMNS=80: 7d drops, 10 spaces, 76 columns' "$LEFT$(sp 10)84k/1000k 8% · cache 4m · misses 0 · 5h 10% 23:00"
sl "$FULL_IN" COLUMNS=60
text_is 'B16: COLUMNS=60: 5h drops next, 5 spaces, 56 columns' "$LEFT$(sp 5)84k/1000k 8% · cache 4m · misses 0"
sl "$FULL_IN" COLUMNS=50
text_is 'B16: COLUMNS=50: misses drop next, 6 spaces, 46 columns' "$LEFT$(sp 6)84k/1000k 8% · cache 4m"
sl "$FULL_IN" COLUMNS=40
text_is 'B16: COLUMNS=40: cache drops last, 7 spaces, 36 columns' "$LEFT$(sp 7)84k/1000k 8%"
sl "$FULL_IN" COLUMNS=35
text_is 'B17: COLUMNS=35: not even context fits, left part and context joined, 32 columns' "$LEFT · 84k/1000k 8%"
sl "$FULL_IN" COLUMNS=5
text_is 'B17: COLUMNS=5: still the left part and context, nothing cut' "$LEFT · 84k/1000k 8%"

# --- No left part (Behaviour 4, Decision 19): nothing to join; the right side alone, padded by 0 or more.
NOLEFT_IN=$(printf '%s' "$FULL_IN" | sed 's/"model":{"id":"claude-opus-5-5"},//')
sl "$NOLEFT_IN" COLUMNS=120
text_is 'no left part, COLUMNS=120: 48 spaces, then the full form' "$(sp 48)$FULL"
sl "$NOLEFT_IN" COLUMNS=72
text_is 'no left part, COLUMNS=72: the full form with no padding and no " · "' "$FULL"
sl "$NOLEFT_IN" COLUMNS=71
text_is 'B18: no left part, COLUMNS=71: 7d drops, 18 spaces, 67 columns' "$(sp 18)84k/1000k 8% · cache 4m · misses 0 · 5h 10% 23:00"

# --- Decision 27: the layout counts the trimmed display_name. The full input with display_name "  Opus GW  "
# (7 columns once trimmed) and no effort: 100 - 4 - 7 - 68 = 21 spaces.
GW_IN="{\"model\":{\"id\":\"my-gateway-opus\",\"display_name\":\"  Opus GW  \"},$CW,
 \"prompt_cache\":{\"caching_observed\":true,\"warm\":true,\"ttl\":\"5m\",\"expires_at\":$(($(date +%s) + 210)),\"misses\":0},
 \"rate_limits\":{\"five_hour\":{\"used_percentage\":10.7,\"resets_at\":1794610800},
  \"seven_day\":{\"used_percentage\":42,\"resets_at\":1794974400}}}"
sl "$GW_IN" COLUMNS=100
text_is 'Decision 27: COLUMNS=100: the trimmed display_name, 21 spaces, 96 columns' "Opus GW$(sp 21)$FULL"

# --- Behaviour 19: every run is current. A run for the same session_id right after another (well inside the
# old 15 s reuse window) with another model shows its own model: nothing from an earlier run is reused.
sess() { # <session_id> <tokens used>: the B1 model and effort with that usage
  printf '{"session_id":"%s","model":{"id":"claude-opus-5-5"},"effort":{"level":"medium"},"context_window":{"context_window_size":1000000,"current_usage":{"input_tokens":%s}}}' "$1" "$2"
}
d=$T/current1
sl_in "$d" "{\"session_id\":\"abc\",\"model\":{\"id\":\"claude-opus-5-5\"},\"effort\":{\"level\":\"medium\"},$CW}"
sl_in "$d" "{\"session_id\":\"abc\",\"model\":{\"id\":\"claude-sonnet-5-5\"},\"effort\":{\"level\":\"medium\"},$CW}"
text_is 'B19: a second run for the same session shows its own model' 'Sonnet 5.5 ◐ medium · 84k/1000k 8%'

# --- Behaviour 20: the script writes no files. A run with a session_id and rate limits leaves the cache
# directory it is given empty: claude-statusline/ is not created.
d=$T/nofiles1
mkdir -p "$d"
sl_in "$d" "{\"session_id\":\"s1\",$OPUS,$CW,\"rate_limits\":{\"five_hour\":{\"used_percentage\":63,\"resets_at\":$FUTURE}}}"
ok 'B20: a run writes nothing under XDG_CACHE_HOME' [ -z "$(ls -A "$d")" ]

# Files the old script left behind are neither read nor changed: the saved 63% five_hour window (resetting in an
# hour) and this session's render saved 1 s ago (showing 84k) make no difference to a run with 150,000 used.
d=$T/leftover1
mkdir -p "$d/claude-statusline"
printf '{"five_hour":{"used_percentage":63,"resets_at":%s}}\n' "$(($(date +%s) + 3600))" >"$d/claude-statusline/rate-limits.json"
printf 'statusline-render 1 %s\nL\037\03717\03717\037%s\037%s\nS\03732\03712\0376\03784k/1000k 8%%\03784k 8%%\n' \
  "$(($(date +%s) - 1))" "$LEFT" "$LEFT" >"$d/claude-statusline/s1.render"
before=$(cksum "$d/claude-statusline/rate-limits.json" "$d/claude-statusline/s1.render")
sl_in "$d" "$(sess s1 150000)"
text_is 'error: leftover files: the line is computed from the input alone' "$LEFT · 150k/1000k 15%"
ok 'error: leftover files: both are left as they were' [ "$(cksum "$d/claude-statusline/rate-limits.json" "$d/claude-statusline/s1.render")" = "$before" ]

# --- Error handling: session_id, the cache directory
d=$T/session1
sl_in "$d" '{"model":{"id":"claude-opus-5-5"},"effort":{"level":"medium"},"context_window":{"context_window_size":1000000,"current_usage":{"input_tokens":84000}}}'
text_is 'error: no session_id: the line is unaffected' "$LEFT · 84k/1000k 8%"
sl_in "$d" "$(sess ../x 84000)"
text_is 'error: a session_id with other characters: the line is unaffected' "$LEFT · 84k/1000k 8%"

if [ "$(id -u)" -ne 0 ]; then
  mkdir -p "$T/ro"
  chmod 555 "$T/ro"
  sl_in "$T/ro/cache" "$(sess s1 84000)"
  rc_is 'error: an unwritable cache directory: exit 0' 0
  text_is 'error: an unwritable cache directory: the line is unaffected' "$LEFT · 84k/1000k 8%"
  ok 'error: an unwritable cache directory: nothing is saved' [ ! -e "$T/ro/cache" ]
  ok 'error: an unwritable cache directory: nothing on stderr' [ ! -s "$T/err" ]
  chmod 755 "$T/ro"
else
  printf 'SKIP: the unwritable cache directory case needs a non-root user\n'
fi

# --- Invariants: one jq per run, never git. Shims count the calls.
mkdir -p "$T/shim"
REALJQ=$(command -v jq)
printf '#!/bin/sh\necho jq >>"%s/calls"\nexec "%s" "$@"\n' "$T" "$REALJQ" >"$T/shim/jq"
printf '#!/bin/sh\necho git >>"%s/calls"\nexit 1\n' "$T" >"$T/shim/git"
chmod 755 "$T/shim/jq" "$T/shim/git"
d=$T/calls1
: >"$T/calls"
sl_in "$d" "$(sess s1 84000)" PATH="$T/shim:$PATH"
ok 'invariant: a run calls jq exactly once' [ "$(grep -c '^jq$' "$T/calls")" -eq 1 ]
: >"$T/calls"
sl_in "$d" "$(sess s1 84000)" PATH="$T/shim:$PATH"
ok 'invariant: a second run for the same session also calls jq exactly once' [ "$(grep -c '^jq$' "$T/calls")" -eq 1 ]
: >"$T/calls"
sl_in "$T/calls2" "$FULL_IN" PATH="$T/shim:$PATH" COLUMNS=60
ok 'invariant: no run calls git' [ "$(grep -c '^git$' "$T/calls")" -eq 0 ]
one_line 'invariant: a narrow run prints one line'

# A 10,050-character display_name still prints.
LONG=$(printf '%10050s' '' | tr ' ' a)
sl "{\"model\":{\"id\":\"gw\",\"display_name\":\"$LONG\"},$CW}"
rc_is 'a 10,050-character display_name: exit 0' 0
text_is 'a 10,050-character display_name: the line is printed' "$LONG · 84k/1000k 8%"

finish
