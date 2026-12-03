#!/usr/bin/env bash
# Deploys the pipeline to Confluent Cloud with the Confluent CLI.
# Usage: ./deploy.sh <environment-id> <kafka-cluster-id> <flink-compute-pool-id>
# Example: ./deploy.sh env-abc123 lkc-xyz789 lfcp-123abc
# Needs: confluent CLI, logged in (confluent login).
set -euo pipefail

ENV_ID="${1:?environment id}"
CLUSTER_ID="${2:?kafka cluster id}"
POOL_ID="${3:?flink compute pool id}"
cd "$(dirname "$0")/sql"

n=0
for f in 01_revenue_health.sql 02_model.sql 03_shoppers.sql 04_agent_and_actions.sql 05_owner_briefings.sql; do
  # split each file into statements: a statement ends at a line ending with ';'
  python3 - "$f" > /tmp/rr_statements.txt <<'PY'
import sys
buf, out = [], []
for line in open(sys.argv[1]):
    if line.strip().startswith('--') and not buf:
        continue
    buf.append(line)
    if line.rstrip().endswith(';'):
        out.append(''.join(buf).strip().rstrip(';'))
        buf = []
print('\0'.join(out), end='')
PY
  while IFS= read -r -d '' stmt || [ -n "$stmt" ]; do
    n=$((n+1))
    name="revenue-rescue-$(date +%s)-$n"
    echo ">> $f (statement $n)"
    confluent flink statement create "$name" \
      --sql "$stmt" \
      --environment "$ENV_ID" \
      --database "$CLUSTER_ID" \
      --compute-pool "$POOL_ID"
    sleep 15
  done < /tmp/rr_statements.txt
done

echo "Done. Turn on Lightning Tables for recovery_actions_v3 and owner_briefings (Cluster > Lightning Tables)."
echo "Check results:  SELECT * FROM recovery_actions_v3;   SELECT * FROM owner_briefings;"
