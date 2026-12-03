#!/bin/sh
# finish the GLM-5.3-Flash Heretic-Maya 2bit download: aria2c range resume for the big GGUF,
# then hf for the small pack files. Ends only when the GGUF has its exact byte size.
DIR=/mnt/ai-models/GLM-5.3-Flash-Heretic-Maya-2bit
NAME=GLM-5.3-Flash-Heretic-Maya-2bit.gguf
GGUF="$DIR/$NAME"
WANT=73461130720
URL="https://huggingface.co/ahmed22xa/GLM-5.3-Flash-Heretic-Maya-2bit/resolve/main/$NAME"
cd "$DIR" || exit 1
export HF_XET_HIGH_PERFORMANCE=1
while [ "$(stat -c%s "$GGUF" 2>/dev/null || echo 0)" != "$WANT" ]; do
  echo "=== gguf attempt $(date -Is) at $(stat -c%s "$GGUF" 2>/dev/null || echo 0)"
  aria2c -c -x16 -s16 -k1M --file-allocation=none --retry-wait=10 --max-tries=0 \
         --console-log-level=warn -d "$DIR" -o "$NAME" "$URL"
  sleep 10
done
echo "=== gguf complete $(date -Is); small files"
hf download ahmed22xa/GLM-5.3-Flash-Heretic-Maya-2bit --local-dir . \
   --include 'pack-2bit/slots/*' --include 'pack-2bit/tokenizer/*' --include 'vision/*' --include 'pack-2bit/index.txt'
echo "COMPLETE $(date -Is) $(stat -c%s "$GGUF")" | tee "$DIR/.DOWNLOAD-DONE"
