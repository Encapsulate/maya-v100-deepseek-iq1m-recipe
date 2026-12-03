# Tuning

Every number here was measured on a single V100 32 GB, 121 GB RAM, 56 threads. Change one thing at a
time and re-measure with `files/verify.sh`.

## Expert placement — the single biggest lever

Maya reads experts that are not in VRAM either from RAM (fast) or from the model file (slow). The
default is *in place in the file*; `--mmap-experts off` copies them into RAM.

| Placement | Fresh 2 432-token prompt | Notes |
|---|---|---|
| in place (`on`), Engram warm | 8.5 s / **283.6 tok/s** | 40 s to load, leaves RAM for page cache |
| copied (`off`), Engram cold | 300 s / 1 tok/s | 98 GB pinned starves the cache |
| copied (`off`), Engram warm | 13.8 s / 176.6 tok/s | 7 min to load |
| `auto` | refused on a tight box | wants CPU-lane GB + 9 GB reserve free |

Use `off` when the box is quiet and you keep the model up. Use `on` if you restart often and would
rather wait 40 s than 5 min — it costs ~26 % prefill.

## The Engram table must stay in page cache

The 110 GB Engram table is read ~48 random 256-byte rows per token. If it is not cached those reads go
to NVMe and prefill collapses to **~1 tok/s** — a 2 417-token prompt took 300 s. Warming it costs ~10 s
warm / ~60 s cold and is worth 280 tok/s:

```sh
cat /path/to/DeepSeek-V4.1-Flash-Engram-IQ4_NL.gguf > /dev/null
```

`files/` runs exactly that as an `ExecStartPre`, so a restart can never start cold.

Corollary: **do not pin the experts into RAM on a box that is tight.** The 98 GB anonymous copy starves
page cache, the Engram falls out, and you lose far more than the copy gains. On 121 GB, in place beat
copying; on 247 GB, in place plus a warm Engram is faster still (283 tok/s prefill against 176).

## Threads and NUMA

Physical cores, not siblings. 28 threads beat 14 here (decode 16.7 against 13.2 tok/s) with prefill
unchanged. Binding the process to one NUMA node with `numactl` made no difference once the Engram was
cached, so it is optional.

## VRAM is worth more than RAM

Nine gigabytes of neighbours (the RAG embedder and reranker) took decode from 21 to 4.6 tok/s. The unit
in `files/` therefore `Conflicts=` them and the gateway evicts them. Anything else holding the card —
another engine, a diffusion server — has the same effect.

## Context

64 K is Maya's own recommendation when the files do not fit in VRAM + RAM, and it is what this recipe
uses. 32 K frees a few hundred MB of cache; 96 K costs it. Beyond 128 K the indexer's cost grows with
the square of the prompt and prefill slows sharply.

## Drafting (DSpark)

Maya measures this itself and only keeps it when it pays. On the unpruned 2-bit build it lost (8.1 vs
8.0 tok/s). Once the model fits, it wins: **+20 % combined, tool calls 13.0 → 21.0 tok/s**. Re-run the
calibration after any quant or placement change:

```sh
systemctl --user stop maya-dsv41
cd /opt/maya && ./maya.sh --config maya-ds4.json --speed-calibration --no-start
systemctl --user start maya-dsv41
```

It needs the GPU to itself — below ~1.5 GB in use it will refuse, which is the intended guard.

## SSD cache

`--ssd-cache auto` builds a RAM store of whole experts. Here it measured **worse** (12.7 vs 13.7 tok/s)
and added six minutes to every load, because it competes with the RAM tier for the same memory. Only
worth testing if you have far more RAM than the model.

## Threads

The CPU lane wants physical cores, not siblings. Maya picks a sensible count (14–28 here). Pinning the
process with `numactl` helps on dual-socket boxes; it is not required.

## What not to bother with

- Raising `--parallel` above 1: each conversation takes VRAM from the expert cache, and at 4–20 tok/s
  you rarely saturate one stream.
- `--reserve-mib` juggling: the default already leaves the desktop alone.
- Bigger quants: IQ2_XXS is 26 GB larger and does not fit; see `README.md`.
