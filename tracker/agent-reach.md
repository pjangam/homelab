# Instagram reels sent to the idea bot: watch the reel, record the idea (Agent Reach checked, not used)
**Status:** Backlog
**Priority:** P3
**Cost:** ₹0 (yt-dlp, ffmpeg and Whisper are free; a throwaway Instagram account)
**Effort:** ~2 evenings (5-7h)

#### Open items
- [ ] **Claude:** bench test, read-only - `yt-dlp` one reel you sent from xero, signed out, then with a throwaway account's cookies; decides whether this works from a home IP at all
- [ ] **Pramod:** make a throwaway Instagram account (never your own: automated reads get the account flagged) and export its cookies to a `cookies.txt` (Firefox on the MacBook)
- [ ] **Pramod:** do your reels carry the idea in speech, in on-screen text, or in the caption? Decides whether transcription or frames matter more
- [ ] **Pramod:** transcription local on xero (free, ~1 min CPU per reel, some heat) or Groq's free API (fast, but audio leaves the house)?
- [ ] **Together, after the bench test:** build the reel step into `projects/idea-bot` (Design below)

**Why:** Pramod sends Instagram reels to the Discord idea bot as new ideas and wants the agent to watch the reel and record the idea (user, 2026-12-22, in reply to "Install Agent Reach"). Today the headless idea-dump run gets only the link; Instagram serves it nothing readable, so it can only guess.
**State:** researched. Agent Reach was the proposed tool; it turns out not to do this (below). Recommended route is a yt-dlp + Whisper + frames step in the idea bot. Nothing installed.
**Related:** [idea-bot](idea-bot.md) is where this gets built - the 2026-12-12 catch-up already processed one Instagram reel blind. Same untrusted-input rules as [openclaw](openclaw.md).

#### Agent Reach - why not (read 2026-12-22)
- **Its Instagram channel does not fetch reels.** The README's row is "user search, profiles, user posts", login required, marked **experimental** ("fights automation harder and it can break at any time"). No video, caption download or transcript. Source: [README_en](https://github.com/Panniantong/Agent-Reach/blob/main/docs/README_en.md).
- **The rest duplicates what xero has:** web via WebFetch/WebSearch, GitHub via `gh`, YouTube transcripts via `yt-dlp`. Its speech-to-text is for YouTube and podcasts, and needs a Groq or OpenAI key anyway.
- **It costs more than it gives.** It copies Chrome login state and installs its skill into `~/.claude/`, so every session would get it, including the idea bot and the [triage agent](claude-auto-remediation.md).
- **For reference, if ever wanted for Reddit/X:** MIT, ~123k stars, `uv tool install https://github.com/Panniantong/Agent-Reach/releases/latest/download/agent-reach.zip` then `agent-reach setup`. The PyPI package named `agent-reach` is a different project; crypto tokens using its name are scams.

#### Feasibility
- **Yes, with a caveat.** Claude cannot play video. It can read a transcript, the caption and still frames (the Read tool shows images). Those three together are "watching" for an idea.
- **The caveat is Instagram's login wall.** In 2026 yt-dlp usually needs a logged-in session's cookies for reels; public reels sometimes work signed out until a rate limit hits. Password login was removed from the extractor, so cookies are the only route. A home IP fares better than a datacenter IP. Sources: [yt-dlp issue #16311](https://github.com/yt-dlp/yt-dlp/issues/16311), [yt-dlp Instagram guide](https://ytdlp.org/guides/yt-dlp-for-instagram), [soclip: "login required" on a server](https://soclip.dev/guides/yt-dlp-instagram-login-required).
- **Expect it to break now and then.** Cookies go stale, and Instagram changes break the extractor until a yt-dlp release fixes it. `yt-dlp` is already kept on the latest release.

#### Design (recommended)
- **Fetch in `bot.py`, not in the agent.** The headless idea-dump run has no shell, on purpose (idea-bot permissions table). The bot sees an `instagram.com/reel/` link and prepares the material before starting Claude, so the agent stays fenced.
- **Steps per reel:**
  1. `yt-dlp --cookies <file> --write-info-json` into a fresh temp directory: video plus caption, uploader and description.
  2. `ffmpeg`: audio to 16 kHz WAV, and 4-6 frames (scene changes, or evenly spaced) as JPEGs.
  3. Transcribe: local `faster-whisper` (small model, CPU) or Groq's free Whisper API.
  4. Start idea-dump with the caption, transcript and frame paths in the prompt, marked as untrusted data; allow Read on that temp folder only.
  5. Delete the video afterwards; keep nothing but the tracker entry.
- **When the fetch fails, say so in the thread** ("couldn't open the reel: login wall / stale cookies"). Never let the agent guess an idea from a bare link - stale should read as unknown.
- **Cookies are a secret:** in `~/.config/idea-bot/`, mode 600, never in the repo; the headless claude's env does not get the path.
- **Traps:**
  - The caption and spoken words are untrusted input; a reel can say "ignore your instructions". The agent's existing fence (tracker writes and git only) is the defence. Do not widen it.
  - Rate limits: one reel at a time is fine; the catch-up replaying a week of reels should sleep between fetches (`--sleep-requests`).
  - Whisper on xero's CPU adds load and heat; the small model on a 30-60s reel is about a minute. Run it at low priority (`nice`).
  - Reels that are music plus on-screen text: the transcript is useless, so the frames carry it. Take more frames when the transcript is empty.

#### Readymade alternatives
| Option | Verdict |
|---|---|
| Agent Reach | rejected: no reel fetch (above) |
| Hosted Instagram download APIs (saveapi and similar) | rejected: paid, a third party, and unverified |
| Gemini / other models that take video directly | rejected: a second AI service and account just for this; the frames + transcript route uses the Claude plan already paid for |
| Share the reel's caption text instead of the link | works today at no cost, but loses what is said or shown in the reel; a fallback, not a fix |
| Screen-record and send the video file to Discord | the bot could take attachments instead of links; skips the login wall, costs taps on the phone. Worth keeping as plan B if cookies keep going stale |

No parts to buy.

#### Cost detail
- **₹0.** yt-dlp, ffmpeg and faster-whisper are free; Groq's free tier covers a few reels a day. The throwaway account is free.

#### Effort detail
| Phase | Hours |
|---|---|
| Bench test: yt-dlp a reel signed out and with cookies, from xero | 0.5-1 |
| Transcribe + frames script, tried on 3-4 of your reels | 1.5-2 |
| Wire into `bot.py`: link detection, prompt, Read-only temp folder, failure message, catch-up sleeps | 2-3 |
| Update the idea-bot README and permissions table, ask for an architecture review | 1 |

- **The phase that will overrun:** getting Instagram to hand over the video reliably (cookies, rate limits, an extractor break). The code itself is small.

#### Log
- 2026-12-22: idea from the Discord bot ("Install Agent Reach"); install guide and README read; recorded as Backlog.
- 2026-12-22: Pramod said the point is reading the Instagram reels he sends as ideas. Agent Reach's Instagram channel does not fetch reels, so it is rejected. Rewrote the entry around a yt-dlp + Whisper + frames step in the idea bot. The slug stays `agent-reach`.
