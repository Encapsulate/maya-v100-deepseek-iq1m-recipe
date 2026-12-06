# Results

All figures from one V100 32 GB (SXM2), Xeon E5-2680 v4 ×2, 121 GB RAM, WD Blue SN580 NVMe. Prompt:
2 432 tokens of unique filler text, `reasoning_effort: none`, 40 output tokens, measured end-to-end
plus the engine's own `prompt … read in … ms` line.

## Prefill (the number that decides whether this is usable)

| Build | Placement | Prompt read | Wall |
|---|---|---|---|
| IQ2_XXS 138.6 GB | in place | 250 s — 9.7 tok/s | 255.8 s |
| IQ1_M 112 GiB | in place | 18.6 s — 130.9 tok/s | 18.6 s |
| IQ1_M | copied to RAM | 13.8 s — **176.6 tok/s** | 17.2 s |

Repeating the same prompt (page cache warm, 2 431 of 2 432 tokens reused): **0.2 s**.

The reference bench from the Maya authors on comparable hardware (V100, 126 GB RAM, a 116.8 GB model,
everything resident) reads 2 048 tokens at 200 tok/s and 8 192 at 510 tok/s. The gap to our 176 is the
model being 112 GiB against their 116.8 GB *with* a busier box.

## Decode

| Configuration | Decode |
|---|---|
| IQ2_XXS, embedder resident | 4.6 tok/s |
| IQ1_M, embedder resident | 4.9 tok/s |
| IQ1_M, embedder stopped | 21.0 tok/s |
| IQ1_M, in place, Engram warm, 256 GB RAM | **26–30 tok/s prose, 47 on predictable output** |
| same, `--dspark-conf 0.3` | 27.3 |
| same, drafting off | 25.4 |
| same, `--ssd-cache auto` | 20.1 |

Decode swings ±20 % between runs of ten samples, so treat the range as the result. Counting or other
highly predictable output drafts almost perfectly and reaches ~47 tok/s; prose does not.

Decode varies with content; the calibration's combined figure was 13.6 tok/s with drafting against 11.3
without.

## Cost of a neighbour

The RAG embedder alone (7 GB VRAM) moved decode from 21 to 4.6 tok/s and prefill from 130 to 9.7. Nine
gigabytes of neighbours is roughly a 3× regression, which is why the service conflicts them and the
gateway kills them.

## Thinking levels

Proof prompt, `max_tokens` 2 500: `low` → 2 397 reasoning chars / 1 541 tokens; `xhigh` → 4 642 / 2 176.
At `max_tokens` 400 all levels collapse to ~200 reasoning tokens because the budget cuts thinking first.

## Load and recovery

- Cold load with the experts copied: **2–5 minutes** (2 m 01 s and 5 m 22 s measured, including tenant
  eviction).
- In place: ~40 s.
- `systemd-oomd` stopped for the session; the RAM tier peaks around 100 GB.

## Method notes

- Numbers are single-run. Decode on this box swings ±30 % with content and cache state; prefill is
  stable.
- The engine reports its own timings in `maya-ds4.log`; wall-clock figures came from `curl -w`.
- Nothing was measured with `--parallel` above 1.

## 2026-12-05 — Coder IQ2_XXS (pruned), 64K, `xhigh`, as it sat in VRAM

The Coder pack (`ISTA-DASLab/DeepSeek-V4.1-Flash-1017-GSQ-RCO-Coder-GGUF`, IQ2_XXS, pruned to 256 experts) on the same card, measured in place, no tuning run beforehand. Config exactly as
running: `--max-context 65536`, `--kv int8`, `--mmap-experts off` (resident expert arena), no drafter
(`--dspark on` is inert on this pack — it has no DSpark head), `--reserve-mib 512`, 28 CPU threads.
VRAM 31.9 GiB of 32. `reasoning_effort: xhigh` on both prompts.

| Metric | Value |
|---|---|
| Prefill, 2 239-token prompt | 6 s — **373 tok/s** (wall 8.5 s with 40 output tokens) |
| Decode, 320 tokens, short prompt | 16 s — **24.3 tok/s**, expert cache 67.8 % |
| Decode on the 2 239-token prompt's own run | 18.4 tok/s, expert cache 45.9 % |

Read this against the IQ1_M figures above, not instead of them: this is a 72 GB pruned pack on a 64K
window, so a fifth to a quarter of every token's experts miss the VRAM tier and are computed on the
CPU lane. Warm-cache counting prompts reach 34.8 tok/s; prose does not. `--mmap-experts on` measured
14.6 tok/s on the same prose prompt and was reverted — mapping the pack rather than filling VRAM with
the hottest experts costs roughly 40 %.

Known ceiling at this geometry: MTP drafting is not available (no drafter in the pack), and the
harness must be told the 64K window — a catalog row still advertising 32 768 makes it refuse a 31 846
token turn with `context_length_exceeded` before the engine ever sees it.

Warm-cache follow-up on the same configuration: repeating the identical prose prompt gives **29.2 tok/s
at 80.2 % hit**, and a live harness conversation — where the working set stays hot turn after turn —
sustains **~35 tok/s**. The 24.3 above is the honest cold-prompt figure; quote 35 only for an ongoing
chat, not for the first request after a load.

## 2026-12-05 — the general IQ1_M model on the same day's build, `xhigh`

Same card, same day, measured so the two models can be compared on one build rather than across
months. Config as running: `--max-context 65536`, `--kv int8`, `--mmap-experts on`, `--dspark on`,
`--reserve-mib 512`, 28 CPU threads, 31.2 GiB VRAM. `reasoning_effort: xhigh`.

| Metric | Value |
|---|---|
| Prefill, 2 239-token prompt | 9 s — **249 tok/s** (wall 11.6 s with 40 output tokens) |
| Decode, 320 tokens, cold prompt | 20 s — **18.1 tok/s**, expert cache 69.8 % |
| Decode, same prompt again (warm) | 15 s — **21.3 tok/s**, expert cache 81.1 % |

Against the Coder above: the general model prefills **slower** (249 vs 373 tok/s) and decodes slower
too (18.1 vs 24.3 cold, 21.3 vs 29.2 warm), on the same card, the same window and the same day. The
Coder's 256-expert pruned routing is the cheaper one to serve; the general model's 386 experts per
layer spread the same 32 GB over more distinct weights, so a quarter to a third of every token's
experts land on the CPU lane.

The headline IQ1_M figures at the top of this file (176 tok/s prefill, 26–30 tok/s decode) were taken
on the 2026-11-28 build with everything resident in RAM and are still the better configuration for
this model; today's numbers are the like-for-like comparison against the Coder, not a replacement.
