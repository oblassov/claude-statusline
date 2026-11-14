# Status line in the global layer

Status: interview complete
Summary: The global layer ships a status line again: a POSIX `sh` script installed with the other scripts under
`hooks/` and registered under `statusLine` in `settings.snippet.json`, showing model and effort on the left and
context, prompt cache and rate limits right-aligned, shortening itself in narrow terminals.

## Goal

After `install.sh`, every Claude Code session shows a status line under the prompt; today it shows none (the live
configuration points at an empty script). The human had one in the pre-rewrite configuration and wants it back,
improved (the human's request, 2026-11-13). What it must make visible at a glance: which model and effort are in
effect (the human's per-session choice in this configuration), how full the context is relative to the
auto-compaction point, how long the prompt cache stays warm and how often it missed, and how much of the 5-hour
and 7-day rate limits is used. It must stay readable when the terminal is narrow or resized, and must cost
little, because it runs every 3 seconds.

## Non-goals

- Session cost, git branch or worktree, session name: offered as new segments and not chosen (Decisions 1).
- The PR number: Claude Code's footer already shows it as a badge.
- Vim mode: dropped; `hideVimModeIndicator` is not set by the snippet (Decisions 1).
- Setting `autoCompactWindow` in the snippet: the human keeps it on `auto` (Decisions 2).
- The gateway spend limit (`rate_limits.spend_limit`): not offered; this configuration's user is a subscriber.
- The old transcript fallback for a Claude Code without `context_window` (Decisions 11).
- Removing the empty `~/.claude/statusline.sh` left in the live configuration: the installer does not own it;
  the human deletes it by hand.
- Remembering an installer "keep" answer across installs (Decisions 13).

## Context

- **The old status line** (`hooks/statusline.sh`, bash, 153 lines; built in `1fe67c2`, `0062da3`, `2e27e6e`;
  deleted in `ab67411`; read with `git show ab67411^:hooks/statusline.sh`). One line: vim mode on the left;
  right-aligned to `$COLUMNS` minus a 4-column margin: context `84k/170k 49%` (against a measured 34k buffer;
  green, yellow from 85k, red from 134k; `-/- --%` before any usage), `cache 4m`, `misses N`, `5h 10% 23:00`,
  `7d 42% Wed 04:00`, joined by ` • `; per-session saved values drawn faint; always exit 0. Its tests were in
  `hooks/test-hooks.sh` (same commit). It cannot return as it was: it used bash features.
- **Status line input and behaviour now** (code.claude.com/docs/en/statusline, read 2026-11-13):
  - Runs at session start, on each assistant message, after `/compact`, on permission-mode and vim-mode
    changes, on `refreshInterval`, and on its own when a rate-limit window reaches `resets_at` or a warm cache
    reaches `expires_at`. Debounced 300 ms; an in-flight run is cancelled by a new trigger. A terminal resize
    is not a trigger.
  - Output is shown only when the script exits 0 with output. ANSI colours are supported. `COLUMNS` is set to
    the terminal width. Notifications share the status line's row outside fullscreen.
  - Fields used: `session_id`, `model.id`, `model.display_name`, `effort.level` (absent when the model has no
    effort), `context_window.context_window_size`, `context_window.current_usage` (`null` before the first
    call and right after `/compact`), `prompt_cache.{warm,caching_observed,ttl,expires_at,misses}` (absent
    until the first response), `rate_limits.{five_hour,seven_day}.{used_percentage,resets_at}` (subscribers
    only, after the first response).
- **Auto-compaction** (code.claude.com/docs/en/model-config, "Default auto-compact thresholds", read
  2026-11-13): with no window set, Claude Code compacts at the model's context limit, except native-1M models,
  which compact "at about 967K tokens". The input does not carry the compaction point.
- **Installer** (`install.sh`): copies the fixed list `HOOK_FILES` and refuses to run when `hooks/` holds a file
  not in it; `HOOK_EXEC` files get mode 755. `settings.snippet.json` is merged leaf by leaf: each scalar is set,
  a different user value is overwritten with a printed note, and the manifest records the previous value so
  uninstall restores it. It never prompts today. It refuses to install without `jq`.
- **Live configuration** (read only, 2026-11-13): `statusLine` = `{type: command, command:
  "$HOME/.claude/statusline.sh", refreshInterval: 2, hideVimModeIndicator: true}`; that script is an empty
  file, so the line is blank now. `modelSettings` saves effort `high` for Opus 5.5.
- **Tests**: `tests/settings.test.sh` allows only the top-level snippet keys `attribution`, `permissions`,
  `sandbox`, `hooks`, and requires hook commands shaped `"${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/hooks/<name>`.
  `tests/syntax.test.sh` parses every script under `hooks/`; `tests/install.test.sh` copies `hooks/*` into its
  source trees; `tests/agnostic.test.sh` scans everything shipped against `tests/stack-words.txt`. Every test
  sources `tests/lib.sh`, which points `HOME`, `CLAUDE_CONFIG_DIR` and `TMPDIR` into a scratch directory.
- **Project constraints** (`CLAUDE.md`): installed scripts are POSIX `sh`, external programs limited to `git`
  and `jq` (plus standard POSIX utilities); shipped files name no stack-specific tool; the live configuration
  directory is never edited, installed into or tested against from a session: the human installs.
- **Glossary**: [Global layer](../GLOSSARY.md#global-layer), [Manifest](../GLOSSARY.md#manifest). No ADR
  concerns the status line. Terms used only in this specification: *full form* and *compact form* of the
  right side (Behaviours 10–12), *full run* and *reuse run* (Decisions 14).

## Public seams touched

1. **The status line script** `hooks/statusline` (new; installed to `<config dir>/hooks/statusline`, mode 755).
   Input: JSON on stdin, environment `COLUMNS`, `TZ`, `HOME`, `XDG_CACHE_HOME`, `PATH`. Observed: its stdout
   (the line, with SGR colour codes: green `32`, yellow `33`, red `31`, blue `34`, orange `38;5;208`, faint
  prefix `2;`), its
   exit status, and the files it leaves under `${XDG_CACHE_HOME:-$HOME/.cache}/claude-statusline/`.
2. **The installer** `install.sh` (exists). Input: an existing `settings.json` and manifest, the answer on
   stdin. Observed: the resulting `settings.json`, `.manifest`, installed files, and what it prints (the
   `[y/N]` prompt, the kept note, overwrite notes); and the same after `--uninstall`.
3. **The settings snippet** `settings.snippet.json` (exists). Observed: its `statusLine` object, checked by the
   `settings` test.

## Behaviours

Inputs below are abbreviated to the fields that matter; `now` is the time of the run; text is shown with colour
codes removed unless a colour is named. Unless stated otherwise, no `COLUMNS` is set.

**The left part: model and effort**

1. Given `model.id` `claude-opus-5-5`, `effort.level` `medium`, `context_window` `{context_window_size:
   1000000, current_usage: {input_tokens: 8500, cache_creation_input_tokens: 5000, cache_read_input_tokens:
   70500, output_tokens: 1200}}`, when the script runs, then it prints exactly one line, `Opus 5.5 ◐ medium ·
   84k/1000k 8%`, beginning with the reset `ESC[0m`, and exits 0. (The thinnest path: input to line.)
   Amended 2026-11-15 (Decision 28): the line is `Opus 5.5 ◐ medium · 84k/1M 8% · cache - · misses - · 5h --% ·
   7d --%`.
2. Given `effort.level` `low`, `medium`, `high`, `xhigh`, `max`, the left part is `Opus 5.5 ○ low`,
   `Opus 5.5 ◐ medium`, `Opus 5.5 ● high`, `Opus 5.5 ◉ xhigh`, `Opus 5.5 ◈ max`; given `ultra`, it is
   `Opus 5.5 ultra`; given no `effort` field, it is `Opus 5.5`. The left part has no colour, except for a
   Fable model (Behaviour 4a). Amended 2026-11-14 (Decision 27): the level is trimmed of surrounding spaces after
   control characters become spaces, and the sign is matched in any case, so `"High"`, `"HIGH"`, `" high "` and
   `"high\n"` give `Opus 5.5 ● high`; a known level is shown in lowercase, an unknown one trimmed in its own case
   (`" Ultra "` → `Opus 5.5 Ultra`).
3. Given `model.id` `claude-haiku-4-5-20251001` → `Haiku 4.5`; `claude-sonnet-4-6[1m]` → `Sonnet 4.6`;
   `us.anthropic.claude-opus-4-8` → `Opus 4.8`; `claude-opus-5` → `Opus 5`; `claude-fable-5-2` → `Fable 5.2`.
   Amended 2026-11-14 (Decision 27): the rule also accepts one Bedrock or Vertex version ending after the date,
   `-v<digits>[:<digits>]` or `@<8-digit date>`, still optionally followed by `[1m]`:
   `anthropic.claude-opus-4-6-v1` → `Opus 4.6`; `global.anthropic.claude-sonnet-4-5-20250929-v1:0` →
   `Sonnet 4.5`; an inference-profile ARN ending `/us.anthropic.claude-opus-4-8-v1:0` → `Opus 4.8`;
   `claude-sonnet-4-5@20250929` → `Sonnet 4.5`.
4. Given `model.id` `my-gateway-opus` and `display_name` `Opus via Gateway`, the name is `Opus via Gateway`;
   given `claude-3-5-sonnet-20241022` and `display_name` `Claude 3.5 Sonnet`, it is `Claude 3.5 Sonnet`. Given
   no usable `model` at all (no `model.id` matching the rule and no `display_name` string), there is no left
   part, even with `effort.level` `medium`: the line is the right side alone, right-aligned by the same rules.
   With no left part there is nothing to join: ` · ` is never placed before the right side; a form fits while
   its padding is 0 or more (Decision 19). Amended 2026-11-14 (Decision 27): `display_name` is trimmed of
   surrounding spaces after control characters become spaces (`"  Opus GW  "` → `Opus GW`, and the layout counts
   the trimmed text); spaces inside are kept. Any other ending of a `claude-` ID (`@default`, `-vintage`,
   `-v1:0:2`) still shows `display_name`.
4a. Given `model.id` `claude-fable-5-2` and effort `low`, the whole left part, `Fable 5.2 ○ low`, is orange
   (SGR `38;5;208`). The same holds when `model.id` or `display_name` contains `fable` in any case
   (`us.anthropic.claude-fable-5-2`, a gateway alias `Fable via Gateway`). Opus, Sonnet and Haiku have no
   colour.

**Context**

5. Given `current_usage` summing (input + cache creation + cache read) to 101,999 with size 1,000,000, the
   segment is `101k/1000k 10%` in green; 102,000 → `102k/1000k 10%` yellow; 203,999 → `203k/1000k 20%` yellow;
   204,000 → `204k/1000k 20%` red. Output tokens never count. Given size 200,000 and 199,999 used, it is
   `199k/200k 99%` yellow.
   Amended 2026-11-15 (Decision 28): the cap is the auto-compact window in effect, capped at
   `context_window_size`; counts from 1,000,000 are written in millions (`1M`); green below 85,000, yellow from
   85,000, red from 170,000: 84,999 → `84k/1M 8%` green; 85,000 → `85k/1M 8%` yellow; 169,999 → `169k/1M 16%`
   yellow; 170,000 → `170k/1M 17%` red; 199,999 of 200,000 → `199k/200k 99%` red.
6. Given `current_usage` `null` and size 1,000,000, the segment is `-/1000k --%` in green; given no usable
   `context_window_size` either, it is `-/- --%` in green. Given usage (e.g. 84,000) but no usable
   `context_window_size`, it is also `-/- --%` in green (Decision 19). Amended 2026-11-14 (Decision 27): a
   `current_usage` object where none of the three counted fields is a number (`{}`, `{output_tokens: 1200}`,
   `{input_tokens: "x"}`) is no usage, `-/1000k --%` green; one numeric field is enough for a sum, and a numeric
   0 is a real zero (`{input_tokens: 0}` → `0k/1000k 0%`).
   Amended 2026-11-15 (Decision 28): `1000k` is written `1M` (`-/1M --%`, `0k/1M 0%`); with an auto-compact
   window in effect, the window replaces the size (`-/220k --%`).

**Prompt cache and misses** (`caching_observed: true` unless stated)

7. Given `warm: true`, `ttl` `1h`: `expires_at` = now + 2000 → `cache 34m` green; now + 1000 → `cache 17m`
   yellow; now + 300 → `cache 5m` red. Given `ttl` `5m`: now + 200 → `cache 4m` green; now + 100 →
   `cache 2m` yellow; now + 20 → `cache 1m` red. Given no `ttl`, it is treated as `5m`.
8. Given `warm: false`, or `expires_at` in the past, or `expires_at` `null`, the segment is `cache cold` in
   blue.
9. Given `misses` 0 → `misses 0` green; 3 → `misses 3` yellow; 5 → yellow; 6 → `misses 6` red. Given
   `caching_observed: false`, or no `prompt_cache`, neither the cache nor the misses segment appears.
   Amended 2026-11-15 (Decision 28): instead of being absent, they show the uncoloured placeholders `cache -` and
   `misses -`; `misses -` also while caching is observed but `misses` is not a number.

**Rate limits** (`TZ=UTC`)

10. Given `five_hour` `{used_percentage: 10.7, resets_at: <2026-11-13 23:00 UTC>}` and `seven_day`
    `{used_percentage: 42, resets_at: <2026-11-18 04:00 UTC, a Wednesday>}`, the segments are `5h 10% 23:00`
    and `7d 42% Wed 04:00`, both green. 74.9 → `74%` green; 75 → `75%` yellow; 89.9 → `89%` yellow;
    90 → red. A window without a numeric
    `resets_at` shows only its label and percentage (`5h 10%`). A window absent from the input does not
    appear. Amended 2026-11-15 (Decision 28): a window absent from the input, or without a numeric
    `used_percentage`, shows the uncoloured placeholder `5h --%` or `7d --%`.
11. **Rate limits only from the input** (amended 2026-11-14, Decision 10). Given a run whose input has
    `five_hour` 63% resetting at now + 3600, then a run (any session) whose input has no `rate_limits`, the
    second run shows no `5h` and no `7d` segment, whatever earlier runs saw. No segment is ever drawn faint.
    Amended 2026-11-15 (Decision 28): the second run shows the placeholders `5h --% · 7d --%`.

**Order and layout**

Behaviours 12–18 amended 2026-11-15 (Decision 28): with `1M` for `1000k` the full right side of Behaviour 12 is
65 columns, and the examples become: `COLUMNS=120` → 34 spaces, 116 columns; `COLUMNS=90` → 4 spaces, 86;
`COLUMNS=89` → joined by ` · `, 85; `COLUMNS=88` → `7d` drops, 21 spaces, 84; `COLUMNS=77` → 10 spaces, up to `5h`,
73; `COLUMNS=57` → 5 spaces, up to misses, 53; `COLUMNS=47` → 6 spaces, up to cache, 43; `COLUMNS=37` → 7 spaces,
context alone, 33; `COLUMNS=32` and `COLUMNS=5` → `Opus 5.5 ◐ medium · 84k/1M 8%`, 29, no padding. With no left
part: `COLUMNS=69` → the right side alone, 65; `COLUMNS=68` → `7d` drops, 18 spaces, 64. Placeholders are laid
out like any segment: with no `prompt_cache` and no `rate_limits` the right side is `84k/1M 8% · cache - · misses
- · 5h --% · 7d --%` (48 columns); `COLUMNS=72` joins it by ` · ` (68 columns), `COLUMNS=71` drops `7d --%`.
Amended 2026-11-15 (Decision 29(b)): placeholders drop before real values. With caching not observed and live
`5h 10% 23:00` and `7d 42% Wed 04:00` (right side 64 columns): `COLUMNS=81` → `misses -` drops, 7 spaces;
`COLUMNS=71` → `cache -` drops too, 7 spaces, `84k/1M 8% · 5h 10% 23:00 · 7d 42% Wed 04:00`; `COLUMNS=60` → then
`7d` drops, 15 spaces, `84k/1M 8% · 5h 10% 23:00`.

12. The right side is the segments in this order, joined by ` · `: context, cache, misses, `5h`, `7d`, e.g.
    `84k/1000k 8% · cache 4m · misses 0 · 5h 10% 23:00 · 7d 42% Wed 04:00` (68 columns). Without a numeric
    `COLUMNS`, the line is the left part, ` · `, and the whole right side.
13. Given that left part (`Opus 5.5 ◐ medium`, 17 columns) and that right side, with `COLUMNS=120`: the line,
    colour codes removed, is 116 columns long: the left part, 31 spaces, the right side. With `COLUMNS=93`: 4
    spaces between them, 89 columns. (Each character counts as one column.)

**Narrow terminal**

14. With `COLUMNS=92` (gap would be 3), the two sides are joined by ` · `: `Opus 5.5 ◐ medium · 84k/1000k 8% ·
    cache 4m · …`, 88 columns.
Behaviours 15–18 amended 2026-11-14 (Decision 9): each segment has one form and is never shortened; when the
right side does not fit, segments drop from the right.

15. With `COLUMNS=91`, the whole right side would leave a gap of 2, so it does not fit and `7d` drops: the line
    is the left part, 21 spaces, `84k/1000k 8% · cache 4m · misses 0 · 5h 10% 23:00`, 87 columns.
16. Narrower still, `5h` drops next, then misses, then cache, each with its separator; the left part and
    context are never dropped. `COLUMNS=80` → the left part, 10 spaces, `84k/1000k 8% · cache 4m · misses 0 ·
    5h 10% 23:00` (76 columns); `COLUMNS=60` → 5 spaces, `84k/1000k 8% · cache 4m · misses 0` (56 columns);
    `COLUMNS=50` → 6 spaces, `84k/1000k 8% · cache 4m` (46 columns); `COLUMNS=40` → 7 spaces, `84k/1000k 8%`
    (36 columns). A right side that leaves a gap of exactly 3 is joined by ` · `, as in Behaviour 14.
17. With `COLUMNS=35` (the left part, ` · ` and context need 32 of the 31 allowed columns), the line is
    `Opus 5.5 ◐ medium · 84k/1000k 8%`, 32 columns, no padding; with `COLUMNS=5`, the same. Nothing else is
    dropped or cut by the script.
18. With no left part (Behaviour 4) and the right side of Behaviour 12: `COLUMNS=72` → the right side alone,
    68 columns, no padding; `COLUMNS=71` → `7d` drops, 18 spaces, then the rest (67 columns).

**Every run is current** (amended 2026-11-14, Decisions 10 and 14)

19. Given a run for `session_id` `abc` with `model.id` `claude-opus-5-5`, then, 2 s later, a run for `abc` with
    `claude-sonnet-5-5`, the second run shows `Sonnet 5.5`. Every run computes every segment from its own
    input; no run shows values from an earlier run's output.
20. The script reads and writes no files. Amended 2026-11-15 (Decision 28): it writes no files, and reads only
    the user settings file `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json`. A run does not create
    `${XDG_CACHE_HOME:-$HOME/.cache}/claude-statusline/`; files an earlier version left there
    (`rate-limits.json`, `<session_id>.render`) are neither read nor changed.

**Installer and snippet**

21. `settings.snippet.json` holds `statusLine` = `{"type": "command", "command":
    "\"${CLAUDE_CONFIG_DIR:-$HOME/.claude}\"/hooks/statusline", "refreshInterval": 3}` and no other
    `statusLine` key; the `settings` test accepts the `statusLine` top-level key, checks that command against
    the hook-command shape, and checks that `hooks/statusline` exists and is executable.
22. Given a configuration directory whose settings have no `statusLine`, when `install.sh` runs (stdin empty),
    then it prints no `[y/N]` prompt, `settings.json` holds the snippet's `statusLine`, and
    `<config dir>/hooks/statusline` exists with mode 755; `install.sh --uninstall` then leaves no `statusLine`
    and no `hooks/statusline`.
23. Given settings with `statusLine` `{type: command, command: "$HOME/.claude/statusline.sh", refreshInterval:
    2, hideVimModeIndicator: true}`, when `install.sh` runs with `y` on stdin, then it prints the prompt naming
    `$HOME/.claude/statusline.sh`, and afterwards `statusLine` is `{type: command, command:
    "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/hooks/statusline (quoted as in the snippet), refreshInterval: 3,
    hideVimModeIndicator: true}`; overwrite notes are printed for `command` and `refreshInterval`. After
    `--uninstall`, `statusLine` is again exactly the original four keys and values. `Y`, `yes`, `YES` behave
    as `y`.
24. Given the same settings, when `install.sh` runs with empty stdin, or with `n`, or with `maybe`, then the
    prompt is printed, a note says the existing status line was kept, `statusLine` is unchanged, the manifest
    records no `statusLine` entry, and `hooks/statusline` is still installed. Running `install.sh` again asks
    again.
25. Given an install that set the snippet's `statusLine` (no prior one, or answered `y`), when `install.sh`
    runs again with empty stdin, then no prompt is printed and `statusLine` is the snippet's.

## Invariants

- The script exits 0 on every input, including every case under **Error handling**.
- The script prints at most one line.
- The script runs no `git` and makes no network access; each run invokes `jq` exactly once when `jq` is present
  and the input is a JSON object. Amended 2026-11-15 (Decision 29(a)): when that call fails with the user settings
  passed, a second call without them follows.
- The script reads and writes no files: its output depends only on its stdin, `COLUMNS`, `TZ` and the current
  time (for the cache's minutes left); `XDG_CACHE_HOME` and `HOME` do not affect it.
  Amended 2026-11-15 (Decision 28): the script writes no files: its working directory, the config directory and
  `XDG_CACHE_HOME` hold after a run exactly what they held before. It reads only the user settings file
  `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json`; its output depends only on stdin, `COLUMNS`, `TZ`, the
  current time, `CLAUDE_CODE_AUTO_COMPACT_WINDOW`, `CLAUDE_CONFIG_DIR`, `HOME` and that file. Settings files in
  its working directory change nothing, and nothing from the settings file but the window reaches stdout or
  stderr.
- The left part (model and effort) and the context segment are never dropped by the script.
- There is no compact form: the cache, misses and rate-limit segments always carry their labels, and context
  always shows `<used>k/<size>k <percent>%` (or its `-` forms of Behaviour 6). No segment is drawn faint.
  Amended 2026-11-15 (Decision 28): context shows `<used>/<cap> <percent>%`, each count in `k` below a million
  and in `M` from it; placeholders are uncoloured, not faint.
- The installer's behaviour for every setting other than `statusLine` is unchanged: the existing `install`
  tests pass as they are, given empty stdin.
- The installer never changes a foreign `statusLine` without a `y`/`yes` answer on stdin.
- Shipped files stay stack-agnostic (`agnostic` test) and the script stays POSIX `sh` (`syntax` test, `lint`).

## Error handling

- `jq` not on `PATH`: prints nothing, exits 0 (Claude Code blanks the line).
- Input that is not a JSON object (`{ broken`, `[]`, empty stdin): prints nothing, exits 0.
- A field of the wrong type (`effort.level: 5`, `context_window_size: "big"`, `used_percentage: "x"`): that
  field is treated as absent, by the rules above; the rest of the line is unaffected.
- `session_id` absent or unusual (e.g. `../x`): no effect on the line; the script does not read it.
- `XDG_CACHE_HOME` pointing into a read-only directory: the line is printed exactly as otherwise, exit 0, with
  nothing written to stderr.
- Files left by an earlier version under `claude-statusline/` (`rate-limits.json`, renders, even a render of
  this session saved 1 s ago): not read and not changed; the line is as with an empty `XDG_CACHE_HOME`.
- A `resets_at` that is a number but not a representable time (`1e300`, `-1e300`): label and percentage only
  (`5h 10%`), as for a non-numeric `resets_at`; the rest of the line is unaffected (Decision 24).
- An empty `effort.level`: treated as absent; no trailing space after the model name (Decision 24).
- A NUL byte after the input: the line is unaffected and nothing is written to stderr (Decision 24).
- More than one JSON value on stdin: only the first is used (Decision 24).
- A `display_name` that is empty or blank after control characters become spaces (`""`, `"  "`, `"\n"`), with a
  `model.id` outside the rule: no left part; no ` · ` before the right side (Decision 25).
- An `effort.level` that is blank after cleaning (`"  "`): treated as absent; no trailing space (Decision 25).
  Amended 2026-11-14 (Decision 27): the same for `"\n"`, which is blank once its control character becomes a
  space; a non-string `model.id` (`5`) shows `display_name`; a `current_usage` that is not an object (`5`) is no
  usage.
- A warm cache whose `expires_at` is more than its TTL ahead (`1e300`, or a local clock behind the server's):
  the minutes left are clamped to the TTL, `cache 60m` for `1h` and `cache 5m` otherwise, green (Decision 25; the
  human chose clamping over `cache cold`, which a lagging local clock would show for a fresh cache).
- `COLUMNS` absent, empty or not a number: the unpadded layout of Behaviour 12.
- Installer: `settings.json` not a JSON object, or an invalid manifest: refused as today, before any prompt.
- Added 2026-11-15 (Decision 28): a user settings file that is missing, unreadable, a directory, not JSON
  (`{ broken`, empty, cut off), or JSON that is not an object (`[]`, `5`): skipped; the cap is
  `context_window_size` unless `CLAUDE_CODE_AUTO_COMPACT_WINDOW` sets a window; nothing on stderr, exit 0.
- Added 2026-11-15 (Decision 28): `modelSettings`, or its entry for the model, not an object: no per-model value in
  that file; its top-level value still applies. A settings value outside the accepted forms is skipped.
- Added 2026-11-15 (Decision 28): `HOME` unset and `CLAUDE_CONFIG_DIR` unset or empty: no user settings; exit 0,
  nothing on stderr. An unusable `CLAUDE_CODE_AUTO_COMPACT_WINDOW` is ignored.
- Added 2026-11-15 (Decision 29(a)): a user settings file that passes the script's readability check but cannot be
  opened when `jq` starts (Claude Code rewriting it): the line is printed without a window; exit 0, nothing on
  stderr.
- Added 2026-11-15 (Decision 28): a working directory that cannot be read, or that holds `.claude/settings*.json`:
  no effect on the line. Without a usable `context_window_size`, whatever the window: `-/- --%` in green.

## Decisions

1. Segments: context, cache, misses and 5h/7d rate limits stay; vim mode is dropped (the human runs in normal
   mode, so `hideVimModeIndicator` is not set either); a model-and-effort segment takes the place vim mode
   had, shaped `<model> <effort sign> <effort>`, e.g. `Opus 5.5 ◐ medium` (the human's choice; agreed with the
   recommendation to add model and effort because they are the human's per-session choice here). It has no
   colour, as vim mode had none, except that a Fable model makes the whole left part orange, 256-colour SGR
   `38;5;208` (the human's choice: Fable is the most expensive model, and switching to it must be a deliberate
   choice that does not go unnoticed; the code `208` and "whole left part, detected by `fable` in `model.id`
   or `display_name`" were decided here, since the basic 16 colours have no orange).
2. Context is measured against the auto-compaction point (the human's choice: that is the number acted on).
   The auto-compact window stays on `auto`. The old 34k buffer is kept only if it is a correct measure, not an
   estimate (the human's rule); the docs give only "about 967K" for native-1M models, so no buffer qualifies.
3. The cap is `context_window_size`, no buffer (agreed with the recommendation: the only exact number in the
   input, and the true compaction point for 200k windows under `auto`; on native-1M windows the segment tops
   out near 96–97%). Numbers and percentage are rounded down; "used" is input + cache creation + cache read,
   as Claude Code computes `used_percentage`.
   Amended 2026-11-15 (Decision 28): the cap is the auto-compact window in effect, from
   `CLAUDE_CODE_AUTO_COMPACT_WINDOW` and the user settings, capped at `context_window_size`; with none, it is
   `context_window_size` as before.
4. Context colours are absolute: green below 102,000, yellow from 102,000, red from 204,000 (the human's
   choice). Consequence stated to the human: on a 200k window the segment never turns red.
   Amended 2026-11-15 (Decision 28): yellow from 85,000, red from 170,000, still absolute.
5. Effort signs: `low` ○, `medium` ◐, `high` ●, `xhigh` ◉, `max` ◈ (the human's choice, over the recommended
   filling circle). No `effort.level`: sign and word left out. An unknown level: its word, no sign (decided
   here; a new level stays visible).
6. The model name is derived from `model.id` (agreed with the recommendation: `Opus 5.5` whatever
   `display_name` holds). Rule: after an optional provider prefix ending in `.` or `/`, an ID
   `claude-<family>-<major>[-<minor>][-<8-digit date>][[1m]]`, major and minor of one or two digits, shows as
   the family with its first letter upper-cased, then `<major>` or `<major>.<minor>`. Any other ID shows
   `model.display_name` verbatim. With neither, there is no left part at all, effort included (the human's
   point: an effort level means nothing without its model). Claude Code always sends `model`, so this is only
   the case of malformed or future input. Amended 2026-11-14 (Decision 27): the rule also accepts one version
   ending after the date, Bedrock `-v<digits>[:<digits>]` or Vertex `@<8-digit date>`, before the optional
   `[1m]`; `display_name` is shown with control characters as spaces and surrounding spaces removed.
7. Cache segment as before (minute countdown rounded up; green, yellow under half the TTL, red under 10%; blue
   `cache cold`), and misses as before (green 0, yellow 1–5, red above 5); both only while `caching_observed`
   is true (amended 2026-11-15, Decision 28: otherwise the placeholders `cache -` and `misses -`).
   `statusLine.refreshInterval` is 3 (the human's choice: to re-align the right side within 3 s of a
   terminal resize, which triggers no event; the interval re-runs the whole line).
8. Layout as before: model and effort left, the rest right-aligned to end 4 columns before `COLUMNS`, the
   line starting with a colour reset; width counted one column per character (agreed with the
   recommendation; a terminal drawing `◐` or `·` two columns wide is off by one per glyph).
9. Narrow terminal (the human's rule): the gap shrinks; at 3 columns or fewer the sides are joined by ` · `
   (threshold decided here: ` · ` is 3 columns, so nothing jumps); when that does not fit, the compact form,
   right-aligned by the same rule; when that does not fit, compact segments drop from the right (`7d`, `5h`,
   misses, cache); left part and context are never dropped. The compact form keeps misses as a bare number and
   shows a cold cache as `cold` (the human's choice); dropping was part of the chosen option.
   Superseded 2026-11-14: one form; when the right side does not fit, segments drop from the right (`7d`, `5h`,
   misses, cache) and are never shortened; the ` · ` join at a gap of exactly 3 stays. Reason: every segment had
   two formats and two sets of tests; one form keeps labels and reset times, at the cost of losing whole
   segments (`7d` first) below about 92 columns where the compact form showed all five.
10. Saved values: only the last-known rate limits, shared by all sessions, in
    `${XDG_CACHE_HOME:-$HOME/.cache}/claude-statusline/rate-limits.json` (agreed with the recommendation: rate
    limits are account-wide; context and cache belong to one session). Each window is saved from a fresh,
    valid value, used faint only while the input lacks that window and before its saved `resets_at`, written
    only when changed; the last write wins.
    Superseded 2026-11-14: nothing is saved; `5h`/`7d` appear only when the run's input carries them, never
    faint. Reason: with the reuse gone (Decision 14) it was the only state the script kept; dropping it makes
    the script stateless (no cache directory, no shared-file writes, no merge logic, no faint style), at the
    cost of no rate limits in a session until its first response. Files the old script left are removed by
    hand, once.
11. Degraded input (decided from the repository): no `jq` or non-JSON input prints nothing and exits 0
    (`install.sh` already requires `jq`). The transcript fallback is dropped: `context_window` is documented,
    and this configuration runs only on this machine with a current Claude Code.
12. Context without usage: `-/1000k --%`, compact `- --%`, green (agreed with the recommendation: the window
    is still known). Without a size either: `-/- --%` (the old text). Amended 2026-11-15 (Decision 28): `-/1M --%`,
    or `-/<window> --%` with an auto-compact window in effect.
13. A foreign `statusLine` (the human chose that the installer asks; agreed with the recommended rule): after
    removing what the previous manifest records, if settings still hold `statusLine.command`, the installer
    prints a `[y/N]` prompt naming that command and reads one line from stdin; `y`/`yes` in any case replaces
    (merged and recorded like any owned setting, restored on uninstall); anything else or end of input keeps
    it (nothing of the snippet's `statusLine` merged or recorded; a note printed; the script still copied).
    Nothing remembered. Keys the snippet does not set stay the user's. Tests that run the installer give it
    explicit stdin, so a test run from a terminal never waits on the prompt.
14. Reuse within 15 s (the human's choice: any value may be up to 15 s late; over the recommended no-cache
    option). A *reuse run* finds a render saved by the same `session_id` less than 15 s ago, re-lays its
    saved segments (both forms, with colours) out for the current `COLUMNS`, and does not run `jq`; any other
    run is a *full run*, which computes everything and saves its render. Renders are one file per session in
    the same directory as the rate limits; files older than a day are removed when a new session's render is
    first saved. Measured on this machine (2026-11-13, 100 runs each): `jq` start about 3.5 ms, `sh` plus
    reading stdin about 4 ms, so a reuse run saves about a third of a ~10 ms run. Consequence stated to the
    human: a model switch, a new response or the cache going cold can show up to 15 s late.
    Superseded 2026-11-14: no reuse; every run computes in full. Reason: the reuse saved about 3.5 ms of a
    ~10 ms run, well inside the 50 ms budget, at the cost of values up to 15 s late and about 130 test lines; a
    shorter window would only work while it exceeds `refreshInterval`, and would still show stale values on the
    run right after a new response.
15. Performance (agreed with the recommendation, adjusted by 14): one `jq` per full run, none per reuse run; no
    `git`, no network; padding with shell built-ins; budget under 50 ms per full run on this machine, checked
    manually, not by an automated timing test.
    Superseded 2026-11-14: one `jq` per run, as there is no reuse run (Decision 14); the 50 ms budget per run
    stays, checked manually.
16. Names (decided from repository conventions): the script is `hooks/statusline`, with no extension, like the
    other installed scripts; its command uses the same `"${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/hooks/<name>`
    shape the `settings` test requires of hook commands. It joins `HOOK_FILES` and `HOOK_EXEC`.
17. Rate-limit colours: green below 75%, yellow from 75%, red from 90%, on the percentage rounded down (the
    human's choice, replacing the old 80%). Reset times as before: `%H:%M` for `5h`, `%a %H:%M` for `7d`, local
    time; without a numeric `resets_at`, label and percentage only.
18. Verification: automated tests at the three seams plus a manual pass after the human installs (agreed with
    the recommendation: only a real session confirms what Claude Code sends, e.g. the `model.id` form). No
    ADR: every decision here is reversible by a later change to the script or snippet.
19. Two gaps found in planning, answered by the human (amended during /implement, 2026-11-13): usage present
    but no usable size shows the same text as no usage and no size, `-/- --%`, compact `- --%`, green (the
    usage number is dropped once the size is unknown); with no left part there is nothing to join, so ` · ` is
    never placed before the right side and a form fits while its padding is 0 or more.
    Superseded 2026-11-14, in part: there is no compact form, so no compact `- --%` (Decision 9). The
    no-left-part rule stays, because the ` · ` join stays: with no left part no ` · ` precedes the right side,
    and a right side fits while its padding is 0 or more.
20. Seams confirmed at /implement (2026-11-13): 1, the script as a command (saved-render age simulated by
    rewriting the render header's epoch, day-old files by `touch -t`); 2, `install.sh` as a command with the
    answer on stdin; 3, the snippet via the `settings` test. Slices in the plan's order 1–10.
21. Fixes after /code-review, chosen by the human (amended during /implement, 2026-11-13): (a) a `statusLine`
    whose recorded command the user has since changed is the user's whole object: removal, on re-install and on
    uninstall, leaves every key of it (a "keep" answer no longer leaves `{command}` alone); (b) a saved render
    whose header epoch or row widths are not plain decimal numbers (leading zero, too long) is treated as
    absent, so the script still exits 0; (c) the padding is one `printf` field, so a wide `COLUMNS` costs no
    more than a narrow one; (d) the `[y/N]` prompt is written to stderr, notes stay on stdout. Not taken:
    reuse delaying values (Decision 14), character-width counting (Decision 8), the first-`session_id` scan,
    a general consent rule for every setting, dropping the render cache.
22. After the re-review (amended during /implement, 2026-11-13): the render width check of 21(b) applies only
    to rows read back from a render; a full run's rows from jq are not checked, so a very long display_name
    still prints. Known limit, left by the human's choice: when the user keeps this configuration's
    `statusLine.command` but edits or adds sibling keys, uninstall still removes the recorded keys one by one
    and can leave an invalid `statusLine` (e.g. `{refreshInterval, padding}`); the cause is per-key ownership,
    which belongs to the deferred general consent rule.
23. After the third review, chosen by the human (amended during /implement, 2026-11-13): (a) the installer
    refuses, before any change or prompt, a `settings.json` whose `statusLine` is not an object, naming it;
    (b) when `date +%s` gives no plain number or fails, the status line computes in full with no reuse and no
    render; (c) statusLine ownership is computed once (`sl_owner`: none, ours, users) and used by both removal
    and the prompt; (d) the README names the status line and the installer's `[y/N]` question. Not taken again:
    findings repeating Decisions 8, 10, 13, 14, 22 and the deferred consent rule.
24. After the review of the 2026-11-14 simplification, chosen by the human (2026-11-14): the four error cases
    above (out-of-range `resets_at`, empty `effort.level`, a NUL in the input, several JSON values); jq reads
    stdin itself and only its first value; the layout, padding included, moves into the jq program, which reads
    `COLUMNS` through `$ENV` and prints the line, so the script is one `jq` call (this replaces the shell
    padding of Decisions 15 and 21(c); output unchanged, about 15 ms a run against 22 ms before on this machine);
    `jq` 1.6 or later is required (`strflocaltime`, `$ENV`). Not taken: the misses colours through the shared
    threshold helper, which would colour a fractional count differently.
25. **Fixes after the second /code-review** (the human's choice, 2026-11-14): the three
    error cases above, each a red slice; `now` read once per run, so expiry at that instant cannot show
    `cache -0m` (not testable deterministically); the layout binds the painted left part and the gap once;
    `tests/lib.sh` loses the setup and helpers left over from claude-config. Not taken: display width of wide
    characters (Decision 8 stands), validation of tiny windows, negative token counts and non-integer misses,
    and a simpler per-run test setup.
26. **Fixes after the third /code-review** (the human's choice, 2026-11-14): `tests/run.sh` fails when no test
    file ran (an empty target, no test files), so a run that checked nothing is never green; the tests pin
    `LC_ALL=C` beside `TZ=UTC`; the assertion helpers share one comparison and one prefix check; `tests/lib.sh`
    removes its scratch directory on INT and TERM too, and `rc_is` clears the previous capture; the End-to-end
    verification below is rewritten for this repository. No behaviour of the script changes. Not taken: Bedrock
    and Vertex model IDs, usage objects without numbers, effort levels in other cases or with spaces, display
    width of wide characters (Decision 8 stands), and the cache-era test setup.
27. **Input forms the status line misread** (designed in /grill and chosen by the human, 2026-11-14). This takes
    three items of Decision 26's "Not taken" list: Bedrock and Vertex model IDs, usage objects without numbers,
    and effort levels in other cases or with spaces. (a) Bedrock and Vertex IDs are covered by the name rule and
    show the short name, so a raw ID sent as `display_name` cannot take ~50 columns and push `7d` and `5h` off
    the line. (b) Only the documented endings are accepted, `-v<digits>[:<digits>]` and `@<8-digit date>`, each
    optionally followed by `[1m]`: a strict rule never turns an unfamiliar ID into a wrong name, so a future
    ending (`@default`) shows `display_name` until the rule is extended. (c) A `current_usage` object where none
    of `input_tokens`, `cache_creation_input_tokens` or `cache_read_input_tokens` is a number counts as no usage,
    `-/<size>k --%`: `0k` and `0%` would claim a measurement that was not made. (d) The effort sign is matched
    after trimming surrounding spaces and ignoring case; spaces inside a level are kept (`"x high"` is unknown).
    (e) A known level is shown in its lowercase word whatever its input case; an unknown level is shown trimmed,
    in its own case. (f) `display_name` loses its surrounding spaces by the same rule as effort: control
    characters become spaces, then leading and trailing spaces are removed. Not taken: display width of wide
    characters (Decision 8 stands), other model ID forms (27(b), Decision 6), and the cache-era test setup.
28. **Context cap, `1M`, placeholders and the test setup** (designed in /grill and chosen by the human,
    2026-11-14; amended during /implement, 2026-11-15). (a) The cap is the auto-compact window in effect for the
    current session and model (the human's rule: "it should always show effective compact window of the current
    session whichever the model is"). The input, hooks and CLI carry no window, so the script mirrors Claude
    Code's settings: `CLAUDE_CODE_AUTO_COMPACT_WINDOW` first, then the user settings
    `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json`, in the one `jq` call. In that file the per-model
    `modelSettings.<canonical name>.autoCompactWindow` beats the top-level `autoCompactWindow`; the canonical name
    `claude-<family>-<M>[-<m>]` comes from the name rule (Decision 6), so a `model.id` outside it gets only the
    top-level value and the env var. A settings value counts when it is a number from 100,000 to 1,000,000; a
    per-model `"auto"` decides that there is no window, over the top-level one; anything else is skipped. The env
    var takes digits, optionally followed by `k` or `M`, counted as 100,000 below that and 1,000,000 above;
    anything else is ignored. The window is capped at `context_window_size`; with none, the cap is
    `context_window_size` (Decision 3), also on native-1M models that compact at "about 967K". Known limits:
    managed settings, the project's `.claude/settings.local.json` and `.claude/settings.json` (the status line's
    working directory follows Claude's `cd`, so it does not locate the project), and the `--autocompact` and
    `--settings` flags. (b) Token counts below 1,000,000 are floored to thousands; from 1,000,000, floored to one
    decimal of millions with `.0` dropped (`1M`, `1.2M`), for used and cap alike. (c) Context colours stay
    absolute: yellow from 85,000, red from 170,000 (the human's choice; amends Decision 4). (d) Whenever a value is
    missing, an uncoloured placeholder stands in, so the line never changes shape: `cache -` and `misses -` when
    `prompt_cache` is not an object or `caching_observed` is not `true` (`misses -` also for a non-numeric
    `misses`); `5h --%` and `7d --%` for a window that is not an object with a numeric `used_percentage`. They are
    laid out and dropped like any segment. A non-subscriber sees `5h --% · 7d --%` for good. (e) The tests give
    each run one scratch directory that is its working directory and its config directory, with
    `CLAUDE_CODE_AUTO_COMPACT_WINDOW` and `COLUMNS` cleared; the shared-cache helper is gone. (f) "Reads and
    writes no files" becomes "writes no files". No ADR: every part can be undone by a later change to the script
    (as Decision 18). Not taken: display width of wide characters (Decision 8 stands), model IDs outside the name
    rule (27(b) stands), and colours relative to the cap. Amended by Decision 29(b): placeholders drop first.
29. **Fixes after the /code-review of Decision 28** (the human's choice, 2026-11-15). (a) The settings file is
    checked in the shell but opened by `jq --rawfile`; when it vanishes or turns unreadable in between (Claude Code
    rewriting it), `jq` stops before reading stdin, and the script runs `jq` once more without it, so the line is
    not blank (chosen over reading the file with `cat` on every run, which costs a process each time). (b) When
    the right side does not fit, placeholders drop before real values: placeholders from the right, then real
    segments from the right; the segments kept stay in their order, and the context is never dropped. Before, a
    live `5h`/`7d` dropped while `cache -`/`misses -` stayed. Where every segment is real, or every one a
    placeholder, the order is that of Decision 9. (c) The name rule's capture is computed once per line, and a
    comment is rewrapped; no behaviour changes. Not taken: a context percentage capped at 100% and colours
    relative to the cap (Decision 28(c) stands), other keyings of `modelSettings` and lenient parsing of
    `CLAUDE_CODE_AUTO_COMPACT_WINDOW` (Decision 28(a) follows the docs), negative or huge token counts (Decision 25).

## Deferred questions

None.

## End-to-end verification

Amended 2026-11-14: this repository has no installer (Behaviours 21–25 were not carried over), and the reuse, the
saved rate limits and the compact form are gone (Decisions 9, 10, 14).

Amended 2026-11-15 (Decision 28): steps 3 and 5 read `1M` for `1000k`, and step 3 shows the placeholders before
the first response; steps 9 and 10 are added.

1. Run `test_all`: passes, with the `statusline` tests covering Behaviours 1–20 (4a included) and every
   Error-handling case for the script.
2. Run `lint`: passes.
3. Manual: copy `statusline` to where `statusLine.command` points (README, "Use"). In a new Opus 5.5 session at
   effort high, the line reads `Opus 5.5 ● high` on the left and `-/1000k --%` on the right before the first
   prompt, with no `5h` or `7d`; after one response, context shows `<n>k/1000k <p>%`, and `cache <m>m`,
   `misses 0`, `5h …` and `7d …` appear, none faint.
4. Manual: narrow the terminal step by step; within `refreshInterval` of each step the right side stays flush
   right, then joins with ` · ` at a gap of exactly 3, then drops `7d`, `5h`, misses and cache in that order; the
   segments left keep their labels.
5. Manual: run `/compact`; the context segment shows `-/1000k --%` until the next response.
6. Manual: `/effort medium`; by the next refresh the left part reads `Opus 5.5 ◐ medium`. `/model fable`; by the
   next refresh it reads `Fable 5.2 <sign> <effort>` in orange.
7. Manual: time 100 runs on a full sample input with `COLUMNS=120`: each under 50 ms.
8. Manual: after a few refreshes, `ls ~/.cache/claude-statusline` shows nothing the script created (files the
   old version left are removed by hand, once: Decision 10).
9. Manual: with `/autocompact` 220k saved for Opus 5.5, a new Opus 5.5 session at effort high shows
   `Opus 5.5 ● high · -/220k --% · cache - · misses - · 5h --% · 7d --%` before the first prompt, the four
   placeholders in the default colour; after one response, context reads `<n>k/220k <p>%` and the real values
   replace the placeholders.
10. Manual: `/model sonnet` (no window saved): by the next refresh the cap is `1M`. `/autocompact 500k`: the cap
    is `500k`. `/autocompact auto`: back to `1M`.
