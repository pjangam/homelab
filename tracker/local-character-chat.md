# Local character chat (a character.ai of our own, no cloud LLM)
**Status:** Backlog
**Priority:** P3
**Cost:** ₹0 (trial on the Mac we have; a GPU box later is budgeted in machine-upgrades)
**Effort:** ~2 evenings (4-6h)

#### Open items
- [ ] **Pramod:** on the 2019 Intel Mac, install Ollama, run an 8B model with `ollama run llama3.1:8b --verbose` and note the `eval rate` - this decides whether the trial is worth setting up
- [ ] **Pramod:** say what it is for: fun characters, a companion with memory, language practice, or family use (picks the model, memory and voice)
- [ ] **Pramod:** check the Mac's free disk (352GB on 2026-09-19) and its AMD GPU in About This Mac > System Report > Graphics
- [ ] **Pramod:** confirm or change the proposals: SillyTavern as the UI, Ollama as the model server
- [ ] **Together, if the speed is bearable:** set up SillyTavern on the Mac, make one character, compare 2-3 models
- [ ] **Together, after a couple of weeks of use:** decide: drop it, keep it on the Mac, or count it as a reason for a GPU box

**Why:** user, 2026-12-15: "can we build something like character.ai but fully local, no claude or other cloud llm". Chat with made-up characters, with nothing leaving the house.
**State:** researched 2026-12-15, nothing installed. What it is for is still unanswered.

| Point | Status |
|---|---|
| Fully local: no Claude, no other cloud LLM | **decided** (user) |
| Built on the personal 2019 16" Intel MacBook Pro for now | **decided** (user) |
| SillyTavern rather than writing our own UI | proposed, not confirmed |
| Ollama as the model server, an 8B model first | proposed, not confirmed |
| Trial on the Mac, then decide on a GPU box | proposed, not confirmed |

#### Feasibility
**Yes, a known build, with slow replies on this Mac.** SillyTavern (chat UI) talks to a local model server; its docs list both Ollama and llama.cpp as [local APIs](https://docs.sillytavern.app/usage/api-connections/). Nothing needs to be written or bought.

**The Mac** (`docs/hardware.md`, recorded 2026-09-19): i7-9750H 6c/12t, 16GB DDR4-2667, 500GB SSD, macOS 15.7.9.

| Question | Answer |
|---|---|
| Does Ollama still support Intel Macs? | **Yes, CPU only**, macOS 14 or newer ([docs](https://docs.ollama.com/macos)). Release v0.40.22 (2026-12-05) checked: the binary contains x86_64 |
| Does llama.cpp? | **No longer as a download.** The macOS x64 build was [removed](https://github.com/ggml-org/llama.cpp/issues/34402) on 2026-12-11; b13171 is the last release found with one |
| Can it use the AMD GPU? | **Not with Ollama.** Only with a self-compiled llama.cpp (Vulkan through MoltenVK); see Rejected |
| Does 16GB fit the model? | 8B (4.9GB) comfortably; 12B (~7.6GB) fits but is tight beside macOS and a browser |

**Speed: estimates, not measured on this Mac.** Scaled by model size from one [user report](https://gist.github.com/khalidhalba-jhu/d066c664e2b3386856d38464cf636692/) on the i9 version of this laptop: 13.4 tok/s writing and 87 tok/s reading the prompt, CPU only, Llama 3.2 3B Q4.

| Model size | Writing | Reading a full 4,000-token chat from scratch |
|---|---|---|
| 3B (2.0GB) | ~13 tok/s | ~45s |
| 8B (4.9GB) | ~5 tok/s | ~2 min |
| 12B (~7.6GB) | ~3-4 tok/s | ~3 min |

- The i7 is the slower chip, so expect these or a little less.
- ~5 tok/s is roughly reading pace; 3 tok/s feels slow.
- **xero is ruled out** (checked 2026-12-15): N5105, 4 cores, no AVX2, no GPU, root disk 87% full with 15GB free. RAM is fine (23GiB available), but CPU is the limit; ~2-4 tok/s on a 3B model (estimate). Same conclusion in [xero-spare-ram](xero-spare-ram.md) and [voice-conversation](voice-conversation.md).

#### Models to try
Sizes from ollama.com, 2026-12-15. Roleplay rankings come from blogs of uneven quality, so judge by trying them.

| Model | Size | Why |
|---|---|---|
| `llama3.1:8b` (Q4_K_M) | 4.9GB | baseline; first speed test |
| Stheno v3.2 8B (Llama 3 roleplay fine-tune) | not checked (~5GB at Q4) | the 8B pick in [roleplay](https://aicompanionpick.com/best-local-llms-for-character-roleplay) lists; drifts past 8K context. Often adult-oriented, so not for family use |
| `qwen3.5:9b` | 7.6GB | newer, general purpose; no roleplay evidence found |
| `mistral-nemo:12b` (Q4_K_M) | 7.5GB | from 2024 but still the usual 12B roleplay pick; slow here |
| `gemma4:12b` | 7.6GB | newer alternative to Nemo, [suggested for SillyTavern](https://bestllmfor.com/guides/sillytavern-local-llm-setup/); slow here |

- Below 4B, models reportedly lose the character over a long chat (same guide). If 8B is too slow, the answer is a GPU, not a 3B model.

#### Design notes
- **UI (proposed): SillyTavern.** Personas, saved chats, group chats, lorebooks and character-card import already exist. Release 1.19.1 (2026-11-19), AGPL-3.0, needs Node 20+.
- **Server (proposed): Ollama.** It is the one of the two that still ships an Intel Mac release.
- **Trap - SillyTavern is not local-only by itself.** It also offers cloud services; AI Horde and Pollinations work without a key. Select Ollama explicitly and use neither. To prove it is local, chat once with Wi-Fi off.
- **Trap - long chats get slow before they get wrong.** Reading the prompt is the hidden cost. An unchanged start of the chat is normally reused between turns; lorebook entries inserted early, group chats, or old messages dropping off a full context force a re-read. Start at 4,096 context with a short character card.
- **Trap - "memory" is not automatic.** Anything beyond the context is forgotten unless summaries or lorebooks carry it. Matters most if the use is a companion.
- **Keep it on the Mac only.** SillyTavern's defaults listen on localhost, port 8000. Phone access waits for the xero step.
- **The Mac is normally asleep**, with a 2019 battery, and runs hot and loud under load. Fine for a trial started by hand; nothing should depend on it.
- **Never on the work M1 Pro.** It would be faster, but it is employer-owned and gets no personal compute.
- **Later, if it earns a GPU box:** the model moves to the GPU; SillyTavern could move to xero as its [Docker image](https://docs.sillytavern.app/installation/docker/) behind Tailscale/Caddy. Its idle memory and xero's root disk need checking first, and it then needs an `endpoints.toml` entry.
- **Voice, optional:** SillyTavern has no Piper provider, and xero's `piper` speaks Wyoming on loopback only, so an adapter is needed. It does have an "OpenAI compatible" provider that takes a local URL, which a local Piper server with that API could serve. Free options with no adapter: macOS system voices, or Kokoro running in the browser.

#### Overlaps
- [local-qwen-delegation](local-qwen-delegation.md): also wants Ollama on a Mac, but is about saving Claude cost and still calls Claude. It names the M2, now known to be the employer's M1 Pro; one Ollama install on the Intel Mac could serve both.
- [machine-upgrades](machine-upgrades.md) "Local LLM": an RTX 3060 12GB at ~40-60 tok/s on 7-8B and ~25 on 14B (estimates there). Regular use here is evidence for it.
- [voice-conversation](voice-conversation.md): a spoken assistant, direction is cloud Haiku. Different goal, but the same GPU box would serve both.

#### Alternatives and what was rejected
| Option | Verdict |
|---|---|
| character.ai itself | no setup and fast, but cloud: fails the one hard requirement |
| Writing our own UI | rejected for now: weeks of work to rebuild what SillyTavern has |
| Open WebUI | good general chat, weaker for characters |
| KoboldCpp | common SillyTavern partner, but v1.126.2 ships an Apple Silicon Mac binary only |
| LM Studio | a third-party listing says Apple Silicon only on Mac; not checked with the vendor |
| llama.cpp on the AMD GPU | not for the trial. The report above got 46-54 tok/s on 3B, but on an **8GB** 5500M, self-compiled, with gibberish unless flash attention is off. This i7 model shipped with a [4GB 5300M as standard](https://support.apple.com/en-us/111932), too small for an 8B model. Homebrew also moved Intel Macs to [Tier 3](https://docs.brew.sh/Support-Tiers), so its build tools may need compiling too |

Revisit the last row only if System Report shows an 8GB GPU.

#### Parts
Nothing to buy.

#### Cost detail
- **Trial:** ₹0. Software and models are free; needs ~20-30GB of the Mac's disk for a few models.
- **GPU box, not in the header:** a used RTX 3060 12GB at ₹18-25k plus a machine to hold it, both estimates from [machine-upgrades](machine-upgrades.md).

#### Effort detail
| Phase | Hours | What |
|---|---|---|
| 1 | 0.5-1 | Ollama, one 8B model, read the speed. **Stop here if it is too slow** |
| 2 | 1-2 | SillyTavern, connect to Ollama, Wi-Fi-off check |
| 3 | 2-3 | one character, compare 2-3 models, tune prompt and context. **The phase that will overrun**: open-ended tinkering |

Moving to xero or adding voice is extra, ~1 evening each (estimate).

#### Log
- 2026-12-15: idea recorded from a conversation; user chose fully local and the Intel Mac for now. xero checked and ruled out. Found: Ollama still supports Intel Macs (CPU only), llama.cpp dropped its Intel Mac download four days earlier.
