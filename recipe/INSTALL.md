# Install

Mechanical, in order. Every command is meant to be pasted. Replace `YOUR_USER` with your login if you
are not `$USER`.

Total: ~15 min of interaction, ~8 min of build, 3–5 h of download (Hugging Face throttles to about
10 MiB/s per IP; more streams do not help).

## 0. Check the box

```sh
nvidia-smi --query-gpu=name,memory.total --format=csv,noheader     # want one V100, 32768 MiB
free -g | awk 'NR==2{print $2" GB RAM"}'                            # want >= 120
df -h /path/with/space | tail -1                                    # want >= 120 GB free, NVMe
nproc                                                               # >= 16, more is better
```

You also need CUDA 12.8 or 12.9 (`/usr/local/cuda-12.9`), `g++-13`, CMake ≥ 3.24, Ninja, and Python ≥
3.10 with `venv`. **CUDA 13 will not build for Volta.**

```sh
sudo apt-get install -y g++-13 cmake ninja-build python3-venv python3-pip
```

## 1. Bootstrap

```sh
git clone https://github.com/Encapsulate/maya-v100-deepseek-iq1m-recipe.git
cd maya-v100-iq1m-recipe
./files/bootstrap.sh
```

It does four things, each idempotent:

1. Verifies the GPU, RAM, disk and toolchain, and stops `systemd-oomd` for the session (it otherwise
   kills a load that briefly fills page cache).
2. Applies the **glibc ≥ 2.42 / CUDA 12.x** header fix (see `TROUBLESHOOTING.md` §1) — backs the header
   up first.
3. Clones the patched Maya fork, branch `v100-iq1m`, which registers the `IQ1_M` rung so the setup can
   name it.
4. Runs Maya's setup up to the build, targeting `sm_70` with `g++-13`.

Expect `engine compiled` at the end. Nothing is downloaded yet.

## 2. Model

```sh
./recipe/files/fetch-model.sh /path/with/120GB
```

112 GiB in four shards, ten ranged streams, every shard retried until its exact size and then checked
against the published sha256. Resumable; survives disconnects and reboots. It refuses to assemble a
shard that fails its hash.

Put it on **NVMe**. The 110 GB Engram table is read ~48 random 256-byte rows per token; on a spinning
disk that alone costs ~450 ms per token.

## 3. Configure

```sh
cd /opt/maya            # or wherever you cloned the fork
./setup.sh --model DeepSeek-V4.1-Flash-1017 --ds4-quant gsq-iq1_m \
  --model-dir /path/with/120GB/deepseek-iq1m \
  --port 8210 --context 65536 --host-compiler g++-13 --download-model --yes
```

- `--context 65536` is the documented choice when VRAM + RAM do not hold the whole model; 32 K if you
  want more expert cache, 96 K if you have RAM to spare.
- `--no-vision` skips the 1 GB vision tower. Drop it if you want pictures.
- The setup writes `maya-ds4.json`, builds the pack and starts the server.

Then set the placement, which the setup leaves at the streaming default:

```sh
python3 - <<'EOF'
import json, pathlib
p = pathlib.Path("maya-ds4.json"); d = json.loads(p.read_text()); a = d["args"]
a[a.index("--mmap-experts") + 1] = "off" if "--mmap-experts" in a else None
if "--mmap-experts" not in a: a += ["--mmap-experts", "off"]
p.write_text(json.dumps(d, indent=1))
EOF
```

`off` copies the experts into RAM instead of reading them from the file on every token. On 121 GB of
RAM that is the difference between 130 and 176 tok/s prefill — see `TUNING.md` for when to prefer
`on`.

## 4. Services

```sh
./recipe/files/install-services.sh
```

Installs and enables:

- `maya-dsv41.service` — the engine, `Restart=on-failure`, `Conflicts=` against the RAG embedder,
  reranker and the usual V100 workers.
- `maya-gw.service` — an on-demand front on port 8260 that starts the engine when a request arrives
  and holds the request until it is ready, so a cold pick never returns a connection error.

Disable anything else that grabs the card:

```sh
systemctl --user disable --now rag-embedding-gguf.service rag-reranker-gpu.service 2>/dev/null
```

## 5. Verify

```sh
./recipe/files/verify.sh
```

Prints health, the placement line, and times a 2 400-token prompt. Healthy output looks like
`13961 routed experts on the CPU lane (…): … copied into RAM` and a prefill above 120 tok/s.

## 6. Harness

Follow `HARNESS.md`. Short version: add the provider block from `files/harness-provider.yml` to your
DSH profile patch, restart DSH, refresh, pick the model.
