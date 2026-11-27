#!/bin/bash
# Health, placement and a timed prefill. Run after a load, not during one.
set -u
GW=http://127.0.0.1:8260
echo "== health"
curl -s -m 10 "$GW/health" | python3 -c 'import json,sys; d=json.load(sys.stdin); print("  status:", d.get("status"), "| model:", d.get("model"), "| ctx:", d.get("max_context"))' 2>/dev/null || echo "  no answer (still loading?)"

echo "== GPU tenants"
nvidia-smi --query-compute-apps=pid,used_memory --format=csv,noheader | sed 's/^/  /'
nvidia-smi --query-gpu=memory.used,memory.total --format=csv,noheader | sed 's/^/  used,total: /'

echo "== placement"
grep -a "routed experts on the CPU lane" /opt/maya/maya-ds4.log 2>/dev/null | tail -1 | sed 's/^/  /' ||
  echo "  (no engine log yet)"

echo "== prefill, 2 400 unique tokens"
python3 - > /tmp/probe.json <<'PY'
import json, random
random.seed(7)
w = "amber lattice quartz harbour tundra cobalt ferrite willow granite piston meadow cipher saffron basalt juniper alloy rivet dune ember flint gossamer heather ingot kelp lantern mortar nettle obsidian pewter quarry resin slate thistle umber vellum whetstone yarrow zephyr".split()
para = " ".join(random.choice(w) for _ in range(180))
text = "Summarise this in one sentence.\n\n" + "\n\n".join(f"Section {i}: {para}" for i in range(8))
print(json.dumps({"model": "deepseek-v4.1-flash", "messages": [{"role": "user", "content": text}],
                  "max_tokens": 32, "reasoning_effort": "none"}))
PY
curl -s -m 600 "$GW/v1/chat/completions" -H 'content-type: application/json' -d @/tmp/probe.json \
  -o /tmp/probe.out -w "  wall: %{time_total}s\n"
grep -a "read in" /opt/maya/maya-ds4.log 2>/dev/null | tail -1 | sed 's/^/  engine: /'
echo
echo "healthy = a placement line saying 'copied into RAM' and prefill above 120 tok/s"
