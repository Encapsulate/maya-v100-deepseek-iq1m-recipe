# DeepSeek V4.1 Flash 1017 Uncensored (IQ1_M) on one 32 GB V100

## Specifications

| | |
|---|---|
| Model | DeepSeek-V4.1-Flash-1017 Uncensored · IQ1_M GSQ-RCO ([weights](https://huggingface.co/AtomicChat/DeepSeek-V4.1-Flash-1017-Uncensored-GSQ-RCO-GGUF)) |
| Parameters | 763 B total / 551.9 B in the transformer, 384 routed experts per layer, 6 active |
| Quantisation | 1.75 bpw, IQ1_M experts, dense tensors higher; 112.4 GiB on disk |
| Engram tables | 110.6 GB IQ4_NL, shared by every rung, memory-mapped and read one row per token |
| Engine | Project Maya `maya-ds4`, built for `sm_70` (this fork, branch `v100-iq1m`) |
| GPU | 1× Tesla V100-SXM2 32 GB, 31.9 GB given to the model |
| Host | 2× Xeon E5-2680 v4 (56 threads), 121 GB DDR4-2400 ECC, NVMe |
| Placement | ~15,700 experts on the CPU lane, ~13,400 of them pinned in RAM, ~2,500 in VRAM |
| Context | 65,536 tokens |
| API | OpenAI `/v1/chat/completions`, `/v1/responses`; Anthropic `/v1/messages`; SSE streaming |
| Serving | `maya-dsv41.service` behind `maya-gw.service` (port 8260), on-demand with GPU eviction |

## Benchmarks

Measured 2026-11-28 on the hardware above, `release_v6` / lm-eval as shipped by the bench suite,
`effort low`, single pass, no repeats. Scores are exact-match after flexible extraction and
sandboxed execution respectively.

| Benchmark | Items | Result |
|---|---|---|
| LiveCodeBench v6 (pass@1, sandboxed) | 20 | **19/20 — 95.0 %** |
| GSM8K (flexible exact match) | 200 | **190/200 — 95.0 % ± 1.5** |

Throughput on the same build, 2 038-token prompt, streaming:

| Metric | Value |
|---|---|
| Prefill | 245–288 tok/s with the Engram table in page cache |
| TTFT | 13.4–18.7 s at 2 K tokens |
| Decode | 26–30 tok/s median on prose, 47 on predictable output |
| Truncated items | 0 |

Reference points from the publisher, same benchmark: the unpruned base scores 89.71 on LiveCodeBench v6
and their pruned Coder 88.57. Sample sizes here are small (20 and 200 items, one pass each); the
interval on the LiveCodeBench figure is wide.


A reproducible, measured recipe for running **DeepSeek-V4.1-Flash-1017 Uncensored, IQ1_M GSQ-RCO** on a
single 32 GB Tesla V100 with [Project Maya](https://github.com/mw00/project-maya), and driving it from
the **DeepSeek Harness** (DSH) with a working picker, context/compaction controls and thinking levels.

Plug and play: `recipe/INSTALL.md` is mechanical, `recipe/files/bootstrap.sh` does the tedious parts, and every step
that bit us is in `recipe/TROUBLESHOOTING.md`.

| | |
|---|---|
| Hardware | 1× Tesla V100 32 GB (SM 7.0), ≥120 GB RAM, NVMe with ~120 GB free |
| Model | [`AtomicChat/DeepSeek-V4.1-Flash-1017-Uncensored-GSQ-RCO-GGUF`](https://huggingface.co/AtomicChat/DeepSeek-V4.1-Flash-1017-Uncensored-GSQ-RCO-GGUF) — `IQ1_M` rung, 112 GiB |
| Engine | Project Maya `maya-ds4` built for `sm_70`, from the patched fork [`Encapsulate/project-maya`](https://github.com/Encapsulate/project-maya/tree/v100-iq1m) branch `v100-iq1m` |
| Result | **176 tok/s prefill** on a fresh 2.4 K prompt, 12–20 tok/s decode, drafting on |
| Licence | MIT for this recipe; the weights keep the base model's licence |

## 2026-12-05 — Coder vs general, same card, same day

Both models measured on one build, `reasoning_effort: xhigh`, 64K window, KV int8, one V100. Cold =
a fresh prose prompt; warm = the identical prompt repeated. Method and caveats in
[`recipe/RESULTS.md`](recipe/RESULTS.md).

| | Coder IQ2_XXS (pruned) | General IQ1_M |
|---|---|---|
| Prefill, 2 239 tokens | **373 tok/s** | 249 tok/s |
| Decode, cold prompt | **24.3 tok/s** (67.8 % hit) | 18.1 tok/s (69.8 %) |
| Decode, warm repeat | **29.2 tok/s** (80.2 %) | 21.3 tok/s (81.1 %) |
| Experts per layer | 256 (pruned) | 386 |

The Coder wins both axes: fewer distinct weights over the same 32 GB means far fewer of each token's
experts fall to the CPU lane. A live conversation sustains ~35 tok/s on the Coder once its working set
is hot; quote that only for an ongoing chat, not for the first request after a load.

The headline figures at the top of this file are from 2026-11-28 with everything resident in RAM and
remain the better configuration for the general model — the table above is the like-for-like
comparison, not a replacement.

## Why this quant

The unpruned 2-bit build (IQ2_XXS, 138.6 GB) does **not** fit 121 GB of RAM. Roughly 20 GB then streams
from NVMe on every token and a fresh 2 432-token prompt took **250 s** (9.7 tok/s) — unusable for agent
work. IQ1_M is 112 GiB and fits, so the same prompt takes **13.8 s**.

The quality cost is smaller than the bit-width suggests, measured by the publisher's own gates:
refusals 88.9 % → 0.0 %, KL to the stock model **0.0207 vs 0.0225 for IQ2_XXS** (closer to stock), MMLU
80.6 vs 82.8 at p=0.75 (noise), GPQA identical. Numbers and methodology:
[`cards/rungs.json`](https://huggingface.co/AtomicChat/DeepSeek-V4.1-Flash-1017-Uncensored-GSQ-RCO-GGUF/blob/main/cards/rungs.json).

## Measured on this hardware

| Configuration | Fresh 2 432-token prompt | Decode |
|---|---|---|
| IQ2_XXS, 138.6 GB | 250 s (9.7 tok/s) | 21 tok/s warm |
| IQ1_M, 112 GiB, experts in place | 18.6 s (130.9 tok/s) | 19.8 tok/s |
| IQ1_M, experts pinned in RAM | 13.8 s (**176.6 tok/s**) | 12–20 tok/s, drafting on |
| IQ1_M + RAG embedder resident (−7 GB VRAM) | 4.6 tok/s | 4.6 tok/s |

The last row is the point: on a 32 GB card, **9 GB of neighbours costs ~3×**. The systemd unit in
`files/` therefore conflicts them away.

### Live run

Click for full size. 19 tok/s decode, 70 % expert-cache hit, 0.2 GB VRAM free, 64 K window, 35 steps into
an agent session on this box. The goal text is pixelated; everything else is unedited.

[![A DSH session on the model at 19 tok/s with a 70 % cache hit](recipe/assets/live-run-small.webp)](recipe/assets/live-run.webp)

## Benchmark by thinking level

2 038–2 064-token prompt, 700-token cap, streaming, two runs per level averaged. `TTFT` is time to the
first streamed token (prefill + queue), `prefill` is prompt tokens over TTFT, `decode` is streamed tokens
over the time after the first one.

| Level | TTFT | Prefill tok/s | Decode tok/s | Reasoning chars | Wall |
|---|---|---|---|---|---|
| `off` | 17.9 s | 114.5 | 17.5 | 0 | 57.6 s |
| `low` | 18.2 s | 113.4 | **20.6** | 1 260 | 51.9 s |
| `high` | 18.5 s | 111.9 | 19.6 | 1 281 | 52.7 s |
| `xhigh` | 18.6 s | 110.8 | 15.5 | **1 417** | 63.7 s |

Reading it:

- **Prefill is flat across levels** (~111–114 tok/s, ~18 s for 2 K). The effort level is a prompt-side
  hint; it does not change how fast the prompt is read.
- **TTFT is dominated by prefill**, so a 2 K prompt costs ~18 s before the first token no matter what
  you pick. Shorter prompts are proportionally cheaper; a 200-token one is ~2 s.
- **Decode is fastest with thinking on, not off.** Reasoning tokens are highly predictable, so DSpark's
  drafts land more often; prose is not. `off` is not the fast option here, `low` is.
- **`xhigh` is the slowest overall** and roughly doubles reasoning volume over `low`. Spend it on proofs
  and hard debugging, not on boilerplate.

Absolute numbers swing ±25 % run to run on this box; treat the ordering, not the digits, as the signal.

## Contents

- [`recipe/INSTALL.md`](recipe/INSTALL.md) — build, model, service. Start here.
- [`recipe/TUNING.md`](recipe/TUNING.md) — placement, context, drafting, the measurements behind each choice.
- [`recipe/HARNESS.md`](recipe/HARNESS.md) — DSH provider, on-demand gateway, context/compaction/thinking settings.
- [`recipe/RESULTS.md`](recipe/RESULTS.md) — full numbers and how they were taken.
- [`recipe/TROUBLESHOOTING.md`](recipe/TROUBLESHOOTING.md) — every failure we hit, with the fix.
- [`files/`](recipe/files/) — units, gateway, downloader, manifest entry, provider YAML.

## Requirements

- NVIDIA driver with CUDA 12.x toolkit (12.8/12.9). **CUDA 13 cannot build for Volta.**
- `g++-13` (CUDA 12.9 rejects newer hosts), CMake ≥ 3.24, Ninja, Python ≥ 3.10 with `venv`.
- 120 GB RAM. Below ~110 GB free the experts stop fitting and throughput collapses.
- NVMe for the model *and* the 110 GB Engram table: the Engram does ~48 random 256-byte reads per
  token, so it can never live on a spinning disk.

## Quick start

```sh
git clone -b v100-iq1m https://github.com/Encapsulate/maya-v100-deepseek-iq1m-recipe.git maya
cd maya
./recipe/files/bootstrap.sh          # box check, glibc/CUDA fix, engine build
./recipe/files/fetch-model.sh              # 112 GiB, sha256-gated, resumable
./recipe/files/install-services.sh   # systemd units + on-demand gateway
```

Then open DSH and pick **GPU · Maya V4.1**. See `recipe/HARNESS.md` for the settings.

Maya's own README is [README.upstream.md](README.upstream.md); its docs are in [`docs/`](docs/).

## Scope

Single GPU, single user, Linux. Written against Maya v1.1.81, driver 580.178.04, CUDA 12.9, glibc 2.43.
Not affiliated with the Maya authors or DeepSeek.
