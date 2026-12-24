#!/usr/bin/env bash
# End-to-end tests for scripts/game-day/run.sh against the fake kubectl in this folder.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUN="${HERE}/../../scripts/game-day/run.sh"
export PATH="${HERE}:${PATH}"
failed=0

run_case() { # name scenario expected_exit expected_report_text
  local name="$1" scenario="$2" want_exit="$3" want_text="$4" dir got=0
  dir="$(mktemp -d)"
  FAKE_STATE="${dir}" FAKE_SCENARIO="${scenario}" \
    "${RUN}" --context lab --yes --steady 0 --interval 0 --out "${dir}/report.md" 2> "${dir}/stderr" || got=$?
  local ok=true
  [[ "${got}" == "${want_exit}" ]] || { echo "  exit ${got}, want ${want_exit}"; ok=false; }
  if [[ -n "${want_text}" ]] && ! grep -qF -- "${want_text}" "${dir}/report.md" 2> /dev/null; then
    echo "  report does not contain: ${want_text}"; ok=false
  fi
  if [[ "${scenario}" != "one-replica" && ! -f "${dir}/cleaned" ]]; then
    echo "  cleanup did not run"; ok=false
  fi
  if ${ok}; then echo "ok    ${name}"; else echo "FAIL  ${name}"; sed 's/^/    /' "${dir}/stderr"; failed=1; fi
  rm -rf "${dir}"
}

run_case "healthy run completes and reports the SLO held" ok 0 "Held: peak 5m error ratio 0.100%"
run_case "fast burn makes the runner abort and clean up" burn 2 "Aborted by runner"
run_case "workflow StatusCheck abort is detected" workflow-abort 2 "Aborted by the workflow's SLO StatusCheck"
run_case "pre-flight refuses with a single replica" one-replica 1 ""
exit "${failed}"
