#!/bin/bash
# cold / warm / prefix-cached prefill+decode measurement against the 8450 test server
U=http://127.0.0.1:8450/v1/completions
run() { # tag cache_prompt
  local tag=$1 cp=$2
  python3 - "$tag" "$cp" <<'PY'
import json,sys
para="The V100 is a Volta-class accelerator with 32 GB of HBM2 and no tensor cores for fp8. "
open('/tmp/q.json','w').write(json.dumps({"prompt":para*6,"n_predict":32,"temperature":0,"cache_prompt":sys.argv[2]=="1"}))
PY
  curl -s -m 1800 -o "/tmp/q.$tag.out" -w '%{http_code} %{time_total}\n' "$U" -H 'content-type: application/json' --data @/tmp/q.json > "/tmp/q.$tag.meta"
  echo "$tag done $(date -Is)" >> /tmp/qwenvl-bench.log
}
: > /tmp/qwenvl-bench.log
run cold 0
run warm 0
run cached 1
echo FINISHED >> /tmp/qwenvl-bench.log
