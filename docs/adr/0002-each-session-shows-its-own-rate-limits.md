# 0002. Each session shows the rate limits of its own last response

Status: Accepted
Date: 2026-12-01

Claude Code fills a session's rate limits from that session's own API responses, so an idle session shows older
5h and 7d values than an active one. Sharing the latest values through a file was rejected: a run gets the same
input on a refresh as after a new response, ordering by the values fails after a limits reset, and telling a new
response apart needs a memory file per session or a call time derived from `prompt_cache.expires_at`, which the
docs do not state. Revisit if Claude Code puts the time of the latest API call in the status line input.
