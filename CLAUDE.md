# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Facts about claude-statusline that the tree cannot show. Terms are defined in `GLOSSARY.md`; hard-to-reverse
decisions are in `docs/adr/`.

## Runtime budget

Claude Code runs the script on every refresh (`refreshInterval` 3) and on each assistant message. A run must take
under 50 ms on the human's machine. The latest measurement, 2026-12-10 after the short forms were added, was
about 10 ms. There is deliberately no automated timing test: time 100 runs of a full input with
`COLUMNS=120` and a user settings file that sets an auto-compact window. See ADR 0001.

## How the auto-compact window is found

- The context segment measures against the auto-compact window because that is the number the human acts on.
  Only exact numbers count. Under "auto", the docs give native-1M models only "about 967K", so no estimate is
  used and the cap falls back to the context window.
- The status line input, hook inputs and the CLI carry no auto-compact window (code.claude.com docs: statusline,
  hooks, model-config, settings; read 2026-11-14). The script therefore copies Claude Code's own resolution from
  those docs: the environment variable first, then the user settings file, where the per-model entry under the
  canonical name beats the top-level value. `autoCompactEnabled` false in the user settings turns both off
  (statusline docs, read 2026-12-23).
- Not read, as known limits: managed settings; the `--autocompact` and `--settings` flags; the project's
  `.claude/settings.local.json` and `.claude/settings.json`. The status line's working directory follows Claude's
  `cd` (checked on 2026-11-14 with `pwd` as the command), so the script cannot locate the project.
- If Claude Code adds the auto-compact window to the status line input, replace the copying with it. If the
  settings docs change how the auto-compact window is chosen, re-check the copy against them.

## Declined proposals

Code reviews keep raising these. The human has declined each one; raise it again only with a new reason.

- Counting display width of wide characters: one column per character stands (ADR 0001).
- Context colours relative to the cap, or a context percentage capped at 100%: colours stay absolute.
- Short names for model IDs outside the name rule: an unfamiliar ID shows the display name until the rule is
  extended, so it is never turned into a wrong name. The same goes for other keyings of per-model settings.
- Lenient parsing of `CLAUDE_CODE_AUTO_COMPACT_WINDOW`: it follows the docs.
- Validating negative or huge token counts, tiny context windows, or non-integer misses.
- Colouring misses through the shared threshold helper: it would colour a fractional count differently.
- Keeping state between runs, removed on 2026-11-14. The render cache: see ADR 0001. The last-known rate limits,
  shared by all sessions and drawn faint, were the only state left; without them a session shows placeholders
  for its rate-limit windows until its first response.

## jq 1.6

The script must keep working on `jq` 1.6 (ADR 0001), but the tests run under whatever `jq` is installed (1.8.2
here), so nothing checks 1.6. After a change to the jq program, confirm that every builtin it uses exists in 1.6,
or run the suite under a 1.6 binary.

## Manual checks

The tests cannot show what Claude Code actually sends. After a change to input handling or layout, check these
in a real session once the human has copied the script (README, "Use"). Sessions never install it themselves.

- New Opus 5.5 session at effort high, with an auto-compact window of 220k saved by `/autocompact`. Before the
  first prompt the left part reads `Opus 5.5 ● high` and the right side `-/220k --% · cache - · misses - · 5h --%
  · 7d --%`, padded apart by the terminal's width. After one response, real values replace the placeholders.
- `/model sonnet` with no auto-compact window saved: the cap reads `1M`. `/autocompact 500k`: `500k`. `/autocompact auto`:
  `1M` again. `/model fable`: the left part turns orange. `/effort medium`: `◐ medium`.
- Vim mode, with vim editor mode on. First, with `hideVimModeIndicator` off, note the look of Claude Code's built-in
  indicator in each mode. Then set `"hideVimModeIndicator": true` in the `statusLine` block of `settings.json`:
  Esc, `i`, `v` and `V` switch the line between nothing, `-- INSERT --`, `-- VISUAL --` and `-- VISUAL LINE --`,
  and each matches the built-in look.
- `/compact`: context shows `-/<cap> --%` until the next response.
- Narrow the terminal step by step. Within 3 s of each step the right side is flush right; at a gap of 3 the
  two sides are joined by ` · `; narrower still, placeholders drop first, then every segment takes its short form
  (`84k 8% · 4m · 0 · 10% 23:00 · 7d 42%`), then `7d`, `5h`, misses and cache drop.
