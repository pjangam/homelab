# Let Claude read Instagram reels (idea bot) and Reddit reviews (decisions) - Agent Reach for Reddit only
**Status:** Backlog
**Priority:** P3
**Cost:** ₹0 (yt-dlp, ffmpeg, Whisper and Agent Reach are free; throwaway Instagram and Reddit accounts)
**Effort:** ~3 evenings (6-9h): reels ~2 evenings (4-6h), Reddit ~1 evening (2-3h)

#### Open items
- [ ] **Claude:** bench test, read-only - `yt-dlp` one reel you sent from xero, signed out, then with a throwaway account's cookies; decides whether reels work from a home IP at all
- [ ] **Pramod:** make a throwaway Instagram account (never your own: automated reads get the account flagged) and export its cookies to a `cookies.txt` (Firefox on the MacBook)
- [ ] **Pramod:** make a throwaway Reddit account for the same reason, logged in in a browser Agent Reach can copy from
- [ ] **Pramod:** transcription local on xero (free, ~1 min CPU per reel, some heat) or Groq's free API (fast, but audio leaves the house)?
- [ ] **Together, after the Reddit account exists:** install Agent Reach on xero, `agent-reach add reddit`, read one review thread; check how it logs in with no desktop Chrome on xero, and move its skill out of the global `~/.claude/skills/`
- [ ] **Together, after the reel bench test:** build the reel step into `projects/idea-bot` (Design below)

**Why:** two uses, both from Pramod on 2026-12-22 in reply to "Install Agent Reach":
- *"read instagram reels I send here as new ideas. you should be able to watch reel and add idea"* - today the headless idea-dump run gets only the link and can only guess.
- *"reddit is useful for looking for reviews on things while making decisions"* - e.g. a grinder or a board choice researched in a session.

**State:** researched. Reels: Agent Reach cannot do it; recommended route is a yt-dlp + Whisper transcript step in the idea bot - the transcript is what the idea bot usually needs (Pramod, 2026-12-22), frames only as a fallback. Reddit: Agent Reach is the only free route left (below). Nothing installed.
**Related:** [idea-bot](idea-bot.md) is where the reel step gets built - the 2026-12-12 catch-up already processed one Instagram reel blind. Same untrusted-input rules as [openclaw](openclaw.md).

#### Reddit for reviews (checked 2026-12-22)
- **Claude Code here cannot read Reddit today.** WebFetch refuses `www.reddit.com` and `old.reddit.com` before any request ("Claude Code is unable to fetch from ..."), including the `.json` URLs - tested 2026-12-22. Same block reported in [claude-code #95326](https://github.com/anthropics/claude-code/issues/95326) and [turboai's write-up](https://www.turboai.dev/blog/claude-code-webfetch-reddit-blocked-guide).
- **WebSearch with "reddit" in the query** returns snippets of threads; enough for a hint, not for reading the comments. Usable today as a fallback.
- **Reddit's own API is closed to new personal apps.** Self-service keys ended 2025-11-11; new access needs explicit approval under the Responsible Builder Policy, rarely granted for personal scripts, and new requests stop after 2026-10-31 per [fetchlayer](https://fetchlayer.dev/blog/reddit-api-closed-2026) and [molehill](https://molehill.io/blog/reddit_killed_self-service_api_keys_your_options_for_automated_reddit_integration) (third-party blogs). Rejected.
- **Agent Reach's Reddit channel** (optional, needs a login) is the free route left. It reads as a logged-in user, from a home IP, at human-ish volume.
- **How it fits the house:**
  - **Interactive sessions only.** It is a CLI, so it needs Bash; the idea bot's headless run has no shell and cannot use it anyway. Check the [triage agent](claude-auto-remediation.md)'s fence does not allow it either.
  - **Skill scope:** `agent-reach setup` installs a skill into `~/.claude/`; keep only Reddit, drop the default channels that duplicate WebFetch, `gh` and `yt-dlp`.
  - **Reddit threads are untrusted input** in a session that has a shell. The same as any fetched page, but a review thread is a favourite place for spam and planted text: read it, never run what it says.
  - **Login copy:** the README says it copies one site's login from Chrome. xero has no desktop Chrome session - unknown whether its own background browser can be logged in directly. That is what the install item finds out.
  - **It breaks when Reddit changes.** An empty result means "could not read", not "no reviews".

#### Agent Reach - what it is and what it is not for (read 2026-12-22)
- **Not for reels.** Its Instagram channel is "user search, profiles, user posts", login required, marked **experimental** ("fights automation harder and it can break at any time"). No video, caption download or transcript. Source: [README_en](https://github.com/Panniantong/Agent-Reach/blob/main/docs/README_en.md).
- **Not for its defaults.** Web, GitHub, YouTube transcripts duplicate WebFetch/WebSearch, `gh` and `yt-dlp`. Its speech-to-text is for YouTube and podcasts, and needs a Groq or OpenAI key anyway.
- **For Reddit, yes** (above).
- **Install:** MIT, ~123k stars, `uv tool install https://github.com/Panniantong/Agent-Reach/releases/latest/download/agent-reach.zip` then `agent-reach setup`, then `agent-reach add reddit`. `uv` is already in `~/.local/bin`. The PyPI package named `agent-reach` is a different project; crypto tokens using its name are scams.

#### Reels: feasibility
- **Yes, with a caveat.** Claude cannot play video, but the idea in Pramod's reels is in the speech, so the transcript plus the caption is the "watching" (Pramod, 2026-12-22: *"transcripts is what we usually need for ideas bot"*). Still frames (the Read tool shows images) are a fallback only.
- **The caveat is Instagram's login wall.** In 2026 yt-dlp usually needs a logged-in session's cookies for reels; public reels sometimes work signed out until a rate limit hits. Password login was removed from the extractor, so cookies are the only route. A home IP fares better than a datacenter IP. Sources: [yt-dlp issue #16311](https://github.com/yt-dlp/yt-dlp/issues/16311), [yt-dlp Instagram guide](https://ytdlp.org/guides/yt-dlp-for-instagram), [soclip: "login required" on a server](https://soclip.dev/guides/yt-dlp-instagram-login-required).
- **Expect it to break now and then.** Cookies go stale, and Instagram changes break the extractor until a yt-dlp release fixes it. `yt-dlp` is already kept on the latest release.

#### Design (recommended)
- **Fetch in `bot.py`, not in the agent.** The headless idea-dump run has no shell, on purpose (idea-bot permissions table). The bot sees an `instagram.com/reel/` link and prepares the material before starting Claude, so the agent stays fenced.
- **Steps per reel:**
  1. `yt-dlp --cookies <file> -x --audio-format wav --postprocessor-args "-ar 16000 -ac 1" --write-info-json` into a fresh temp directory: audio only, plus caption, uploader and description. No video kept.
  2. Transcribe: local `faster-whisper` (small model, CPU) or Groq's free Whisper API.
  3. Start idea-dump with the caption and transcript in the prompt, marked as untrusted data. No file access needed, so the agent's fence does not change at all.
  4. **Fallback only - transcript empty or a few words** (music over on-screen text): fetch the video, `ffmpeg` 4-6 frames as JPEGs, and allow Read on that temp folder for that run.
  5. Delete the temp folder afterwards; keep nothing but the tracker entry.
- **When the fetch fails, say so in the thread** ("couldn't open the reel: login wall / stale cookies"). Never let the agent guess an idea from a bare link - stale should read as unknown.
- **Cookies are a secret:** in `~/.config/idea-bot/`, mode 600, never in the repo; the headless claude's env does not get the path.
- **Traps:**
  - The caption and spoken words are untrusted input; a reel can say "ignore your instructions". The agent's existing fence (tracker writes and git only) is the defence. Do not widen it.
  - Rate limits: one reel at a time is fine; the catch-up replaying a week of reels should sleep between fetches (`--sleep-requests`).
  - Whisper on xero's CPU adds load and heat; the small model on a 30-60s reel is about a minute. Run it at low priority (`nice`).
  - Whisper hallucinates on music-only audio (repeated phrases, "thanks for watching"). Treat a short or repetitive transcript as empty and use the frame fallback, or tell the thread the reel had no speech.

#### Readymade alternatives
| Option | Verdict |
|---|---|
| Agent Reach for reels | rejected: no reel fetch (above); kept for Reddit only |
| Reddit API / hosted Reddit APIs | rejected: closed to new personal apps; hosted ones are paid scrapers |
| Hosted Instagram download APIs (saveapi and similar) | rejected: paid, a third party, and unverified |
| Gemini / other models that take video directly | rejected: a second AI service and account just for this; the transcript route uses the Claude plan already paid for |
| Share the reel's caption text instead of the link | works today at no cost, but loses what is said or shown in the reel; a fallback, not a fix |
| Screen-record and send the video file to Discord | the bot could take attachments instead of links; skips the login wall, costs taps on the phone. Worth keeping as plan B if cookies keep going stale |

No parts to buy.

#### Cost detail
- **₹0.** yt-dlp, ffmpeg and faster-whisper are free; Groq's free tier covers a few reels a day. Agent Reach is free (its paid "Cloud" is not considered). The throwaway accounts are free.

#### Effort detail
| Phase | Hours |
|---|---|
| Reddit: install Agent Reach, add the Reddit channel, get the login working on xero, read one review thread | 1.5-2.5 |
| Reddit: scope the skill (drop defaults, out of the global folder), check the triage fence | 0.5 |
| Bench test: yt-dlp a reel signed out and with cookies, from xero | 0.5-1 |
| Transcribe script, tried on 3-4 of your reels | 1-1.5 |
| Wire into `bot.py`: link detection, transcript in the prompt, failure message, catch-up sleeps | 1.5-2 |
| Frame fallback for speechless reels (can wait until one turns up) | 0.5-1 |
| Update the idea-bot README and permissions table, ask for an architecture review | 1 |

- **Cheapest and most decisive first:** the Reddit half is independent and shorter; either half can be done alone.
- **The phases that will overrun:** logins - getting Instagram to hand over the video reliably (cookies, rate limits, an extractor break), and getting Agent Reach logged in to Reddit on a machine with no desktop Chrome. The code itself is small.

#### Log
- 2026-12-22: idea from the Discord bot ("Install Agent Reach"); install guide and README read; recorded as Backlog.
- 2026-12-22: Pramod said the point is reading the Instagram reels he sends as ideas. Agent Reach's Instagram channel does not fetch reels, so it is rejected. Rewrote the entry around a yt-dlp + Whisper + frames step in the idea bot. The slug stays `agent-reach`.
- 2026-12-22: Pramod added Reddit, for reviews while making decisions. Tested: WebFetch refuses reddit.com (www, old, `.json`); Reddit's API is closed to new personal apps. Agent Reach's Reddit channel brought back as the route for that half; budget raised to ~3 evenings.
- 2026-12-22: Pramod: *"transcripts is what we usually need for ideas bot"*. Reel step is now audio-only download + Whisper; frames demoted to a fallback for speechless reels, so the agent needs no file access in the normal case.
