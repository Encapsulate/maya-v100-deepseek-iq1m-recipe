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
