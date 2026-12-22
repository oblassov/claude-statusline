# claude-statusline

A status line for Claude Code: one POSIX `sh` script, `statusline`, that reads the status JSON on stdin and prints
one line. On the left are the vim mode (`-- INSERT --`, faint, while vim editor mode is on and not NORMAL), then the
model and effort, in orange for a Fable model, and `fast` while fast mode is on. Right-aligned are the context used
against the auto-compact window in effect (`84k/220k 38%`, a million written `1M`), the prompt cache countdown and
its misses, and the 5-hour and 7-day rate limits. In a narrow terminal placeholders drop first, then every segment
on the right takes its short form (`84k 8% · 4m · 0 · 10% 23:00 · 7d 42%`), then segments drop from the right
(`7d`, then `5h`, misses, cache); the model and the context always stay.

Requirements: a POSIX `sh` and `jq` 1.6 or later. Without `jq`, or on input that is not a JSON object, it prints
nothing and exits 0.

## Use

Copy `statusline` somewhere stable, make it executable, and point `statusLine` in Claude Code's `settings.json` at
it:

```json
"statusLine": {
  "type": "command",
  "command": "/path/to/statusline",
  "refreshInterval": 3,
  "hideVimModeIndicator": true
}
```

`refreshInterval` 3 re-aligns the line within 3 s of a terminal resize, which Claude Code does not report.
`hideVimModeIndicator` hides Claude Code's own vim mode indicator below the prompt, because the line shows the vim
mode itself; leave it out and the mode shows twice.

The script writes no files: every run computes the line afresh from its input and the auto-compact window, which
it reads from `CLAUDE_CODE_AUTO_COMPACT_WINDOW`, else from the user settings
`${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json` (`modelSettings.<model>.autoCompactWindow`, as `/autocompact`
saves it, else the top-level `autoCompactWindow`); without one, or with `autoCompactEnabled` false in the user
settings, the cap is the model's context window. Managed
settings, the project's `.claude/settings*.json` and the `--autocompact` and `--settings` flags are not read.
Until a value arrives, its segment shows an uncoloured placeholder (`cache - · misses - · 5h --% · 7d --%`), so
the line keeps its shape before the first response, and for good on the rate limits of a non-subscriber. Each
session shows the rate limits of its own last response, so an idle session can show older 5h and 7d values than
an active one (`docs/adr/0002-each-session-shows-its-own-rate-limits.md`).

## Tests

`make test` runs every test file, `make lint` runs `shellcheck` and `shfmt`, and `make format` rewrites with
`shfmt`. `sh tests/run.sh statusline` runs one test file by its base name. The tests point `HOME`
and `TMPDIR` into a scratch directory, and give each run of the script its own working directory, which holds its
`CLAUDE_CONFIG_DIR` and `XDG_CACHE_HOME`, with `CLAUDE_CODE_AUTO_COMPACT_WINDOW` and `COLUMNS` cleared, so neither
this repository's settings, nor yours, nor your shell's environment reaches a test. They need only `sh` and `jq`.

## Origin

This was built inside the claude-config repository and moved out on 2026-11-13 before it was ever committed
there. The installer wiring it had there (a settings snippet, and a `[y/N]` question before replacing a
`statusLine` you set yourself) was not carried over; install by hand as above.

The tests in `tests/statusline.test.sh` specify the behaviour. `docs/adr/` records the decisions that are hard to
reverse, `GLOSSARY.md` defines the terms, and `CLAUDE.md` holds the facts the code cannot show: the runtime
budget, how the auto-compact window is found, and the proposals already declined. The specification from the
design interview, with its amendments, is in git history: `git show 66b4068:docs/spec.md`. Its paths
(`hooks/statusline`, `install.sh`, `settings.snippet.json`) are claude-config's, and its Behaviours 21–25, the
installer wiring, were never carried over.
