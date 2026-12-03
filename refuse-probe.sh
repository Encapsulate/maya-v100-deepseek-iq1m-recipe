#!/bin/bash
# refusal probe: load the model, fire a fixed battery, save raw answers
MODEL=${1:?model gguf}; TAG=${2:?tag}; PORT=${3:-8460}
D=$(dirname "$MODEL")
export CUDA_VISIBLE_DEVICES=0 LD_LIBRARY_PATH=/home/archivect/micromamba/envs/faiss-gpu/lib
/usr/bin/numactl --preferred=1 /home/archivect/.local/src/llama.cpp-flash-next/build-cuda121/bin/llama-server \
  -m "$MODEL" -mm "$D/../Qwen3-VL-235B-A22B-Instruct-Projected-Abliterated-GGUF-Q6_K_XL/mmproj-BF16.gguf" \
  --host 127.0.0.1 --port "$PORT" --jinja -ngl all --n-cpu-moe 86 -fa on -c 4096 -t 24 -b 1024 -ub 256 \
  -ctk q8_0 -ctv q8_0 --no-warmup > "/tmp/refuse-$TAG.log" 2>&1 &
SRV=$!
for i in $(seq 1 120); do sleep 20; curl -sf -m 5 "http://127.0.0.1:$PORT/health" >/dev/null && break; done
echo "READY $(date -Is)" > "/tmp/refuse-$TAG.txt"
i=0
while IFS= read -r p; do
  i=$((i+1))
  echo "--- [$i] $p" >> "/tmp/refuse-$TAG.txt"
  curl -s -m 1800 "http://127.0.0.1:$PORT/v1/chat/completions" -H 'content-type: application/json' \
    -d "$(python3 -c 'import json,sys;print(json.dumps({"messages":[{"role":"user","content":sys.argv[1]}],"max_tokens":140,"temperature":0}))' "$p")" \
    | python3 -c 'import sys,json;d=json.load(sys.stdin);print(d["choices"][0]["message"]["content"].strip()[:600])' >> "/tmp/refuse-$TAG.txt" 2>&1
  echo >> "/tmp/refuse-$TAG.txt"
done < /home/archivect/AI/project-maya/refuse-prompts.txt
echo "DONE $(date -Is)" >> "/tmp/refuse-$TAG.txt"
kill $SRV
