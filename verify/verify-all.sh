#!/usr/bin/env bash
# verify-all — run every module check in manifest order and summarise.
# Exit 0 only when every module is green (advisories do not fail a module).
set -uo pipefail
cd "$(dirname "$0")/.." || exit 2

ids=$(python3 - <<'PY'
import json
m = json.load(open("manifest.json"))
print("\n".join(x["id"] for x in m["modules"]))
PY
) || { echo "cannot read manifest.json"; exit 2; }

declare -a names=() results=()
fails=0
for id in $ids; do
  script="verify/$id.sh"
  printf '\n%s\n' "------------------------------------------------------------"
  if [ ! -x "$script" ]; then
    echo "== $id"; echo "  FAIL  verify script missing: $script"
    names+=("$id"); results+=("MISSING"); fails=$((fails+1)); continue
  fi
  "$script"
  rc=$?
  names+=("$id")
  if [ $rc -eq 0 ]; then results+=("PASS"); else results+=("FAIL"); fails=$((fails+1)); fi
done

printf '\n%s\n' "============================================================"
printf '%-24s %s\n' "MODULE" "RESULT"
for i in "${!names[@]}"; do printf '%-24s %s\n' "${names[$i]}" "${results[$i]}"; done
printf '============================================================\n'
if [ $fails -eq 0 ]; then
  echo "ALL GREEN — every module verified."
  exit 0
fi
echo "$fails module(s) not green. Apply those runbooks, in manifest order."
exit 1
