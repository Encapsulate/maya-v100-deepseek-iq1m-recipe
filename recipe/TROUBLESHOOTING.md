# Troubleshooting

Every one of these happened while building this. Most cost hours; the fixes are short.

## 1. `nvcc: exception specification is incompatible … cospi / sinpi / rsqrt`

glibc ≥ 2.42 declares those three with `noexcept(true)`; CUDA 12.x's `__host__ __device__` declarations
are `noexcept(false)`. Neither `-fpermissive` nor a `noexcept` macro helps, and CUDA 13 drops Volta.

Fix — remove `__THROW` from those three declarations so they carry no exception specification at all.
`files/bootstrap.sh` does it and keeps a `.bak-maya` copy:

```c
#ifdef __cplusplus
extern double cospi (double __x);
#else
__MATHCALL_VEC (cospi,, (_Mdouble_ __x));
#endif
```

Applied to `cospi`, `sinpi`, `rsqrt` in `/usr/include/$(gcc -dumpmachine)/bits/mathcalls.h`. Harmless to
other CUDA projects on the box.

## 2. `not a GGUF file` after a download that had every correct size

The fetcher derived its resume offset from bytes on disk but wrote with `curl -o`, which truncates and
restarts at offset 0. Every retry discarded the prefix and shifted the file; sizes still matched.

Rule: **append only** (`>>`), derive the range from the bytes actually present, and gate on the
publisher's sha256 — never on size. `files/fetch-model.sh` does all three.

## 3. Download dies whenever the harness restarts

A `systemd-run --user` unit created from a shell lives in that session's slice. Use
`--property=Slice=background.slice` (and `Restart=on-failure`) so it is independent.

## 4. `cudaMalloc failed: out of memory` on load, or 7 GB sitting unused

The engine plans its VRAM split once, at load. A tenant that appears later (RAG embedder, reranker,
another engine, an Ollama model) either breaks the load or is simply never used.

- The unit `Conflicts=` the usual suspects.
- The gateway kills **every** GPU tenant before starting and restarts the engine if one appeared while it
  was resident, so the model always gets the whole card.
- Disable the RAG GPU services outright if you do not need them: `systemctl --user disable --now
  rag-embedding-gguf rag-reranker-gpu`.

## 5. Requests fail with a transport error right after a pick

Loading takes 2–5 minutes. Point DSH at the gateway (8260), never at the engine (8210) — the gateway
holds the request until `/health` is ok.

## 6. `--mmap-experts auto` copies nothing

`auto` wants the CPU-lane size **plus a 9 GB reserve** free. At 103.6 GB needed against 116.8 GB free it
still refused. Use `off` explicitly when the box is quiet.

## 7. `systemd-oomd killed … processes` with nothing in dmesg

It kills the whole session when the RAM tier loads. `sudo systemctl stop systemd-oomd` for the run.

## 8. Everything is suddenly 3× slower

Check `nvidia-smi --query-compute-apps`. Anything beside the engine costs expert cache. `files/verify.sh`
prints the free VRAM and the placement line so a regression is visible immediately.

## 9. The picker's thinking levels all behave the same

`maxTokens` is too low — thinking is budgeted at about half of it and gets cut first. Use ≥ 4 096.

## 10. Model refuses things it should not

The weights are already abliterated; if something still declines, turn the inference-time ablation on
(`--ablate-auto on`, or `"ablate": true` per request).
