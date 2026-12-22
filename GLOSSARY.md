# Glossary

The words this project uses for its domain concepts, with their exact meanings. Use these words, in these
senses, in conversation, specifications, code and tests.

## Auto-compact window

The number of tokens at which Claude Code compacts the conversation, as the user chose it for the current model
(with `/autocompact`, a setting, or the environment).

- **Boundaries:** "auto", nothing set, or auto-compact turned off means no auto-compact window is in effect. The value chosen may be
  larger than the context window; the **Cap** is what never exceeds it.
- **Not to be confused with:** **Context window** (the model's full capacity); **Rate-limit window** (a usage
  limit of the account).
- **Avoid:** bare "window" (three concepts share it); "compaction point" and "compact window" (the same thing
  under other names).

## Cap

The number the context used is measured against: the auto-compact window in effect, or the context window when
there is none.

- **Boundaries:** never more than the context window. No cap when the context window is unknown.
- **Avoid:** "size" and "limit" (each names the context window).

## Context used

The tokens the conversation takes up after the latest call: input plus cache creation plus cache read plus
output. It equals the token count Claude Code's verbose mode shows above the input box.

- **Boundaries:** absent before the first call and right after compaction. A usage report with none of the four
  counts, or with only zeros, is absent, not zero.

## Context window

The model's full token capacity, as Claude Code reports it for the session (for example 200k or 1M).

- **Not to be confused with:** **Auto-compact window** (where compaction happens, at most this); **Cap** (what
  the context segment measures against).

## Effort sign

The glyph shown before a known effort level in the left part. The glyph fills up as the effort rises.

- **Boundaries:** only for known levels, matched in any case. An unknown level shows its word with no sign.

## Gap

The run of spaces between the left part and the right side.

- **Boundaries:** with a left part, a right side fits when the gap is 3 or more. A gap of exactly 3 joins the
  two sides with ` · ` instead of spaces. Without a left part there is nothing to join, and a right side fits
  with 0 or more spaces before it.

## Left part

The segments at the start of the line: the vim mode when one shows, then the model's name, the effort and, while
fast mode is on, `fast`, joined by one space.

- **Boundaries:** never dropped. Without a usable model name the model and effort are absent, and the vim mode
  stands alone. With neither, the left part is absent. The model and effort are uncoloured, except orange for a
  Fable model. The vim mode is faint.
- **Not to be confused with:** **Right side**.

## Name rule

The rule that turns a Claude model ID into its short name (`claude-opus-5-5` → `Opus 5.5`) and gives the
canonical name that per-model settings are keyed by.

- **Boundaries:** accepts a provider prefix, a date, one Bedrock or Vertex version ending, and the 1M suffix.
  Any other ID shows Claude Code's display name instead, and has no canonical name.

## Placeholder

The uncoloured text a segment shows while its value is missing (`cache -`, `misses -`, `5h --%`, `7d --%`). It
keeps the line the same shape.

- **Boundaries:** laid out like any segment, but dropped before every real segment. Never faint.
- **Not to be confused with:** the context segment's `-` forms (`-/1M --%`). Those are coloured, never dropped,
  and not placeholders.

## Rate-limit window

One of the account's two usage limits, 5-hour and 7-day, each with its used percentage and reset time.

- **Boundaries:** shared by every session of the account. Shown only when the current input carries it,
  otherwise as a placeholder.
- **Avoid:** bare "window".

## Right side

The segments after the left part, in the fixed order context, cache, misses, 5h, 7d, right-aligned to end 4
columns before the terminal's width.

- **Boundaries:** when it does not fit, placeholders drop first, from the right; then every segment takes its
  short form at once; then real segments drop, from the right. The context is never dropped.
- **Avoid:** "compact form" (say short form). "Full form" in older text means the whole right side.

## Segment

One item of the line: a value, with its label where it has one, drawn in its colour. Both sides are made of
segments: the left part holds up to two (the vim mode, then the model, the effort and `fast`), and the right side holds
five (context, cache, misses, 5h, 7d).

- **Boundaries:** shown whole or not at all, never cut mid-text. A segment of the right side may also have a
  short form. Only segments of the right side drop, and the context segment never does.
- **Not to be confused with:** **Left part** and **Right side** (the two sides of the line, each made of
  segments).

## Short form

The shorter text a segment of the right side shows when the right side does not fit otherwise: the context
without its cap (`84k 8%`, `- --%`), the cache and misses without their labels (`4m`, `cold`, `2`), 5h without
its label (`10% 23:00`), and 7d without its reset time (`7d 42%`).

- **Boundaries:** every segment of the right side takes it at once, after the placeholders have dropped and
  before any real segment drops. Placeholders and the left part have none.
- **Avoid:** "compact form".

## Vim mode

The editing mode Claude Code reports while vim editor mode is on (`vim.mode`), shown as the first segment of the
left part in place of Claude Code's own indicator below the prompt.

- **Boundaries:** shows `-- <mode> --`, faint, for every mode except NORMAL, which shows nothing. Absent when
  vim editor mode is off or the mode is blank. Never dropped.
- **Not to be confused with:** Claude Code's built-in indicator below the prompt, which `hideVimModeIndicator`
  hides.
- **Avoid:** "vi mode" and "vi input status" (the same thing under other names).
