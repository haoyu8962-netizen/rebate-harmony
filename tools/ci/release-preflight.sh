#!/usr/bin/env bash
# QA-07 / QA-09。只读核验实际交付包，不签名，不分发。
set -euo pipefail
if [[ $# -ne 1 || ! -f "$1" ]]; then
  echo 'usage: release-preflight.sh path/to/Release.hap' >&2
  exit 2
fi
dir="$(cd "$(dirname "$0")" && pwd)"
python3 -B "$dir/../legal/test_bundle.py"
python3 -B "$dir/../launch/test_check.py"
blocked=0
bash "$dir/release-scan.sh" "$1" || blocked=1
python3 -B "$dir/../legal/bundle.py" check --env prod --hap "$1" || blocked=1
python3 -B "$dir/../legal/check_agent.py" "$1" || blocked=1
python3 -B "$dir/../launch/check.py" --hap "$1" || blocked=1
exit "$blocked"
