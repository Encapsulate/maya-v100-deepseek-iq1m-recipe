#!/bin/bash
# Download the IQ1_M rung: 4 shards, 10 ranged streams, per-shard sha256 gate.
# Append-only so a retry resumes instead of shifting bytes. Survives disconnects.
#   usage: fetch-model.sh /path/on/nvme
set -u
DEST="${1:-}"
[ -n "$DEST" ] || { echo "usage: $0 /path/on/nvme"; exit 1; }
DEST="$DEST/deepseek-iq1m"
REPO=AtomicChat/DeepSeek-V4.1-Flash-1017-Uncensored-GSQ-RCO-GGUF
B="https://huggingface.co/$REPO/resolve/main"
declare -A SZ=( [1]=39358830464 [2]=39176113248 [3]=39997334720 [4]=2188841824 )
declare -A SHA=(
 [1]=6e3f0d5ff53d00428ec32c079db9e8255cb410ccaa435e5342aaa8a47fe1339d
 [2]=34d68c99fdae9948f9f0af0dafe308e805ce0a78d2c48641b24cc57242fdc0af
 [3]=fb1dd52e9029400beb3457da7f819bbdd18eafe8a28eb12a8151db391bf0cd1e
 [4]=25eb979db1aac9da8d9f8603fbc99694e361d2526440df71433f7242e0342e98
)
mkdir -p "$DEST" || exit 1
cd "$DEST" || exit 1

part() { # file index lo hi want
  local f=$1 i=$2 lo=$3 hi=$4 want=$5 out=$1.p$2 n=0 have
  while :; do
    have=0; [ -f "$out" ] && have=$(stat -c%s "$out")
    [ "$have" -eq "$want" ] && return 0
    [ "$have" -gt "$want" ] && { rm -f "$out"; have=0; }
    n=$((n+1)); [ "$n" -gt 60 ] && { echo "GAVE UP $out"; return 1; }
    until curl -s --max-time 8 -o /dev/null https://huggingface.co/api/version; do sleep 20; done
    curl -sL --fail --retry 8 --retry-delay 5 --retry-all-errors --speed-time 45 --speed-limit 2048 \
      -r "$((lo+have))-$hi" "$B/$f" >> "$out"
    sleep 2
  done
}

for n in 1 2 3 4; do
  f="DeepSeek-V4.1-Flash-1017-GSQ-RCO-IQ1_M-0000$n-of-00004.gguf"
  if [ -f "$f" ] && [ "$(stat -c%s "$f")" = "${SZ[$n]}" ] && \
     [ "$(sha256sum "$f" | cut -d' ' -f1)" = "${SHA[$n]}" ]; then
    echo "shard $n: already complete"; continue
  fi
  rm -f "$f"
  echo "shard $n: ${SZ[$n]} bytes"
  if [ "$n" = 4 ]; then
    part "$f" x 0 $((SZ[$n]-1)) "${SZ[$n]}" && mv "$f.px" "$f"
  else
    s=${SZ[$n]}; t=$((s/3))
    part "$f" 0 0 $((t-1)) "$t" &
    part "$f" 1 "$t" $((2*t-1)) "$t" &
    part "$f" 2 $((2*t)) $((s-1)) $((s-2*t)) &
    wait
    cat "$f.p0" "$f.p1" "$f.p2" > "$f.asm" && mv "$f.asm" "$f" && rm -f "$f.p0" "$f.p1" "$f.p2"
  fi
  got=$(sha256sum "$f" | cut -d' ' -f1)
  [ "$got" = "${SHA[$n]}" ] || { echo "SHA MISMATCH on shard $n: $got"; exit 1; }
  echo "shard $n: sha256 ok"
done

# the Engram table is shared by every rung: link it if it is already on this box
if [ ! -e Engram ]; then
  mkdir -p Engram
  src=$(find "$(dirname "$DEST")" -maxdepth 3 -name 'DeepSeek-V4.1-Flash-Engram-IQ4_NL.gguf' -print -quit 2>/dev/null)
  if [ -n "$src" ]; then
    ln -sfn "$src" "Engram/DeepSeek-V4.1-Flash-Engram-IQ4_NL.gguf" && echo "Engram: linked to $src"
  else
    echo "Engram: fetching 110 GB (needed once, shared by every rung)"
    curl -L --fail --retry 8 -C - -o "Engram/DeepSeek-V4.1-Flash-Engram-IQ4_NL.gguf" \
      "https://huggingface.co/ISTA-DASLab/DeepSeek-V4.1-Flash-1017-GSQ-RCO-GGUF/resolve/main/DeepSeek-V4.1-Flash-Engram-IQ4_NL.gguf"
  fi
fi

echo
echo "model: $DEST"
echo "next:  cd /opt/maya && ./setup.sh --model DeepSeek-V4.1-Flash-1017 --ds4-quant gsq-iq1_m --model-dir $DEST --port 8210 --context 65536 --host-compiler g++-13 --download-model --yes"
