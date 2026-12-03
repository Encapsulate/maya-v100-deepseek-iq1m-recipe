#!/bin/sh
# finish the Qwen3-VL-235B Projected-Abliterated Q6_K_XL download (aria2c range resume, shards in order)
D=/home/archivect/8TDB/AI/model-library/llm/gguf/Qwen3-VL-235B-A22B-Instruct-Projected-Abliterated-GGUF-Q6_K_XL
BASE=https://huggingface.co/Nekotekina/Qwen3-VL-235B-A22B-Instruct-Projected-Abliterated-GGUF/resolve/main
cd "$D" || exit 1
for i in 1 2 3 4 5; do
  N="Qwen3-VL-235B-A22B-PAB-Q6_K_XL-0000$i-of-00005.gguf"
  case $i in 1) W=49645493728;; 2) W=49550223008;; 3) W=49900480576;; 4) W=49644036032;; 5) W=1713389952;; esac
  while [ "$(stat -c%s "$N" 2>/dev/null || echo 0)" != "$W" ]; do
    echo "=== $N attempt $(date -Is) at $(stat -c%s "$N" 2>/dev/null || echo 0)/$W"
    aria2c -c -x16 -s16 -k1M --file-allocation=none --retry-wait=10 --max-tries=0 \
           --console-log-level=warn -d "$D" -o "$N" "$BASE/$N"
    sleep 10
  done
done
echo "COMPLETE $(date -Is)" | tee "$D/.DOWNLOAD-DONE"
