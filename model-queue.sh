#!/usr/bin/env bash
# model-queue.sh - fetch the queued models to the 8TB volume AFTER the two running downloads finish.
# Manifest: model-queue.list  (url <TAB> bytes <TAB> dest dir <TAB> filename)
# Safe to stop and restart: aria2c resumes from the byte offsets already on disk.
set -u
LIST=/home/archivect/AI/project-maya/model-queue.list
GLM_DONE=/mnt/ai-models/GLM-5.3-Flash-Heretic-Maya-2bit/.DOWNLOAD-DONE
QWEN_DONE=/home/archivect/8TDB/AI/model-library/llm/gguf/Qwen3-VL-235B-A22B-Instruct-Projected-Abliterated-GGUF-Q6_K_XL/.DOWNLOAD-DONE
LOG=/home/archivect/8TDB/AI/model-library/llm/gguf/model-queue.log
FREE_MIN_GB=40

exec 9>/home/archivect/8TDB/AI/model-library/llm/gguf/.model-queue.lock
flock -n 9 || { echo "another queue run holds the lock"; exit 1; }

say() { printf '%s %s\n' "$(date -Is)" "$*" | tee -a "$LOG"; }

need=$(awk -F'\t' '{s+=$2} END{printf "%d", s/1e9}' "$LIST")
free=$(df -BG --output=avail /home/archivect/8TDB | tail -1 | tr -dc '0-9')
if (( free < need + FREE_MIN_GB )); then
  say "NOT ENOUGH SPACE: need ${need} GB + ${FREE_MIN_GB} GB headroom, have ${free} GB on /home/archivect/8TDB"
  exit 2
fi

say "queue armed: $need GB, ${free} GB free"
say "waiting for the two running downloads to finish"
while :; do
  [[ -f $GLM_DONE ]] && [[ -f $QWEN_DONE ]] && break
  sleep 60
done
say "running downloads are complete, starting the queue"

fail=0
while IFS=$'\t' read -r url bytes dir name; do
  [[ -z ${url:-} ]] && continue
  mkdir -p "$dir"
  if [[ $(stat -c%s "$dir/$name" 2>/dev/null || echo 0) == "$bytes" ]]; then
    say "skip (already complete): $name"
    continue
  fi
  say "start $name ($(( bytes / 1000000 )) MB)"
  aria2c -c -x16 -s16 -k1M --file-allocation=none --retry-wait=15 --max-tries=0 \
         --console-log-level=warn -d "$dir" -o "$name" "$url" 2>>"$LOG"
  got=$(stat -c%s "$dir/$name" 2>/dev/null || echo 0)
  if [[ $got == "$bytes" ]]; then
    say "ok $name"
  else
    say "INCOMPLETE $name ($got / $bytes) - rerun the queue to resume"
    fail=1
  fi
done < "$LIST"

if (( fail == 0 )); then
  say "QUEUE COMPLETE"
  touch /home/archivect/8TDB/AI/model-library/llm/gguf/.QUEUE-DONE
else
  say "queue finished with gaps; run again to resume"
fi
