#!/usr/bin/env bash
# dl-status.sh - live view of the two background model downloads (Ctrl-C to quit)
# Counts allocated bytes only (du), so aria2c's sparse pre-extents do not inflate the numbers.
set -u

GLM_FILE=/mnt/ai-models/GLM-5.3-Flash-Heretic-Maya-2bit/GLM-5.3-Flash-Heretic-Maya-2bit.gguf
GLM_TOTAL=73461130720
QWEN_DIR=/home/archivect/8TDB/AI/model-library/llm/gguf/Qwen3-VL-235B-A22B-Instruct-Projected-Abliterated-GGUF-Q6_K_XL
QWEN_TOTAL=201616192576
TICK=${TICK:-2}
STATE=${TMPDIR:-/tmp}/dl-status.state.$$

alloc() { du -sk "$1" 2>/dev/null | cut -f1 || echo 0; }
human() { awk -v b="${1:-0}" 'BEGIN{split("B KiB MiB GiB TiB",u," ");i=1;while(b>=1024&&i<5){b/=1024;i++}printf "%.1f %s",b,u[i]}'; }

draw_bar() { # pct
  local p=$1 w=34 fill i
  fill=$(( p * w / 100 ))
  for ((i=0;i<fill;i++)); do printf '#'; done
  for ((i=fill;i<w;i++)); do printf '.'; done
}

show() { # label done total unit
  local label=$1 done=$2 total=$3 unit=$4 pct rate=0 eta=-- state color prev
  pct=$(( total > 0 ? done * 100 / total : 0 ))
  prev=$(awk -v k="$label" '$1==k{print $2}' "$STATE" 2>/dev/null); prev=${prev:-$done}
  if (( done > prev )); then rate=$(( (done - prev) / TICK )); fi
  printf '%s %s\n' "$label" "$done" >> "$STATE.new"
  if (( rate > 0 )); then
    eta=$(awk -v r="$rate" -v l="$((total-done))" 'BEGIN{s=l/r;printf "%dh%02dm",int(s/3600),int(s%3600/60)}')
  fi
  state=$(systemctl --user is-active "$unit" 2>/dev/null || true)
  if [[ ${state:-inactive} == active ]]; then color=$'\e[32m'; else color=$'\e[31m'; fi
  printf '  %-5s %s%5d%%\e[0m [%s] %10s / %-10s %10s/s  eta %-7s %s%s\e[0m\n' \
    "$label" "$color" "$pct" "$(draw_bar "$pct")" "$(human "$done")" "$(human "$total")" \
    "$(human "$rate")" "$eta" "$color" "${state:-inactive}"
}

: > "$STATE"
while :; do
  g=$(( $(alloc "$GLM_FILE") * 1024 ))
  q=$(( $(alloc "$QWEN_DIR") * 1024 ))
  : > "$STATE.new"
  printf '\e[H\e[2J'
  printf '  model downloads - %s - Ctrl-C quits\n\n' "$(date '+%H:%M:%S')"
  show GLM "$g" "$GLM_TOTAL" glm-download
  show QWEN "$q" "$QWEN_TOTAL" qwenvl-download
  mv "$STATE.new" "$STATE"
  printf '\n'
  df -h /mnt/ai-models /home/archivect/8TDB | awk 'NR>1{printf "  %-24s %s free of %s (%s used)\n",$6,$4,$2,$5}'
  printf '\n  aria2c: %s process(es)   units: %s\n' \
    "$(pgrep -c aria2c || echo 0)" "$(systemctl --user is-active glm-download qwenvl-download 2>/dev/null | paste -sd' ' -)"
  q=$(systemctl --user is-active model-queue 2>/dev/null || echo inactive)
  printf '  queue: %s   %s\n' "$q" "$(tail -1 /home/archivect/8TDB/AI/model-library/llm/gguf/model-queue.log 2>/dev/null | cut -c1-90)"
  printf '  latest transfer line:\n'
  journalctl --user -u glm-download -u qwenvl-download -n 3 --no-pager -o cat 2>/dev/null | cut -c1-120 | sed 's/^/    /'
  sleep "$TICK"
done
