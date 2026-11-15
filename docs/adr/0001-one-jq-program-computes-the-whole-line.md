# 0001. One jq program computes the whole line

Status: Accepted
Date: 2026-11-14

## Context

Claude Code runs the status line command on every refresh (every 3 s here), on each assistant message and on
several other events, and cancels a run still in flight when a new one starts. The line is shown only when the
command exits 0 with output. The budget is under 50 ms per run on the human's machine. Measured on 2026-11-13
(100 runs each): starting `jq` costs about 3.5 ms, and `sh` plus reading stdin about 4 ms, so every extra process
is a visible share of a run.

The input is JSON, so `jq` is needed in any case. The script must be POSIX `sh` with no programs beyond `jq` and
the standard utilities. The first versions split the work: the shell read stdin, `jq` extracted the fields, and
the shell did the padding and right-alignment with `printf`. Each value crossing from `jq` to the shell had to
survive quoting and splitting, and the shell's handling of stdin created its own error cases: a NUL byte after
the input, or several JSON values on stdin.

## Alternatives considered

### The shell does the layout, jq only extracts fields
This was the first design. It keeps the layout in the more familiar language. It lost because a run took about
22 ms against 15 ms with everything in `jq` (measured 2026-11-14, when the layout moved into `jq`), and because the hand-off between the two languages caused error
cases that disappear once `jq` reads stdin itself and takes only the first value.

### Skip jq on most runs by reusing a saved render
A run that found a render saved by the same session less than 15 s earlier re-laid it out for the current width
without starting `jq`. It saved about 3.5 ms of a ~10 ms run (measured 2026-11-13), well inside the budget, but showed values up to
15 s late (a model switch, a new response, a cache going cold) and cost about 130 test lines. It was removed on
2026-11-14.

### Read the settings file with a separate process on every run
When the user settings file vanishes between the shell's check and `jq` opening it (Claude Code rewriting it),
`jq` stops before reading stdin. Reading the file with `cat` first would avoid that, but it costs a process on
every run to cover a rare race. A second `jq` run, without the file, after a run that was given it fails, was
chosen instead (2026-11-15).

## Decision

The script is a thin `sh` wrapper. It exits 0 when `jq` is missing, locates the user settings file, and runs one
`jq -n` program. That program reads the first JSON value on stdin, reads `COLUMNS` and the environment through
`$ENV` and the settings file through `--rawfile`, then computes every segment, the drop order, the padding and
the line, and prints it. No other program runs: no `git`, no network access. The one exception: when that run
fails and the settings file was passed to it, `jq` runs once more without the file. `jq` 1.6 or later is
required (`$ENV`, `strflocaltime`).

## Consequences

- One `jq` run per run (two in the fallback), about 15 ms on 2026-11-14. Input parsing, field validation and
  layout live in one place, and no field value passes through shell quoting.
- The fallback cannot tell the settings-file race from any other failure. Input that is broken or empty also
  triggers the second run, which fails too and prints nothing; that costs one more process, on input Claude Code
  does not send.
- The program is a single-quoted shell string, so it cannot contain a single quote, not even in a comment.
- `jq` is less familiar than shell and harder to debug; helpers that newer `jq` versions have (`trim`) are
  defined by hand to keep 1.6 working.
- Widths are counted in characters, not terminal columns: `jq` has no display-width function, so a terminal
  that draws `◐` or `·` two columns wide is off by one per glyph.
- The 50 ms budget has no automated test. It is checked by hand (see `CLAUDE.md`).
- Revisit if the layout must count display width, if `jq` stops being available where the script runs, or if
  Claude Code starts sending the values the script now computes.
