#!/usr/bin/env bash
# Scripted game day for demo-app: the runner around the Chaos Mesh workflow in
# gitops/chaos/demo-app/game-day-workflow.yaml.
#
#   1. pre-flight checks (right cluster, Chaos Mesh up, >= 2 demo-app replicas, Prometheus answers)
#   2. steady in-cluster load (load.yaml) and a recorded steady state
#   3. start the workflow, sample the SLO every --interval seconds
#   4. abort everything if the 5m error ratio stays above the fast-burn threshold
#      (a second guard next to the workflow's own StatusCheck)
#   5. always clean up (trap), then write a Markdown report for docs/game-days/
#
# Usage: scripts/game-day/run.sh --context <kube-context> [--yes] [--steady 300]
#          [--interval 30] [--threshold 0.072] [--out docs/game-days/<date>-demo-app-run.md]
# Needs: kubectl, jq. Prometheus is reached through the API server's service proxy,
# so no port-forward is needed.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "${HERE}/../.." && pwd)"

NAMESPACE=apps-demo
WORKFLOW=demo-app-game-day
WORKFLOW_FILE="${REPO}/gitops/chaos/demo-app/game-day-workflow.yaml"
LOAD_FILE="${HERE}/load.yaml"
PROM_PROXY="/api/v1/namespaces/monitoring/services/kube-prometheus-stack-prometheus:9090/proxy/api/v1/query"
SLO_SELECTOR='{slo="demo-app-availability"}'

CONTEXT=""
ASSUME_YES=false
STEADY_SECONDS=300
INTERVAL=30
THRESHOLD=0.072 # 14.4 x the 0.5% error budget = the fast-burn page threshold
FAILURES_TO_ABORT=2
MAX_MINUTES=35 # workflow deadline is 30m
OUT="${REPO}/docs/game-days/$(date -u +%F)-demo-app-run.md"

usage() { sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-0}"; }
log() { printf '%s  %s\n' "$(date -u +%H:%M:%S)" "$*" >&2; }
die() { log "ERROR: $*"; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --context) CONTEXT="$2"; shift 2 ;;
    --yes) ASSUME_YES=true; shift ;;
    --steady) STEADY_SECONDS="$2"; shift 2 ;;
    --interval) INTERVAL="$2"; shift 2 ;;
    --threshold) THRESHOLD="$2"; shift 2 ;;
    --out) OUT="$2"; shift 2 ;;
    -h | --help) usage 0 ;;
    *) log "unknown argument: $1"; usage 1 ;;
  esac
done

# An explicit context on every call: a game day must never land on the wrong cluster
# because someone's current context changed in another terminal.
[[ -n "${CONTEXT}" ]] || die "--context is required (kubectl config get-contexts)"
command -v kubectl > /dev/null || die "kubectl not found"
command -v jq > /dev/null || die "jq not found"
k() { kubectl --context "${CONTEXT}" "$@"; }

# Instant query -> first sample's value, or "NaN" when there is no data
prom() {
  local q encoded
  q="$1"
  encoded="$(jq -rn --arg q "${q}" '$q | @uri')"
  k get --raw "${PROM_PROXY}?query=${encoded}" |
    jq -r 'if .status == "success" and (.data.result | length) > 0
           then .data.result[0].value[1] else "NaN" end'
}

pct() { awk -v v="$1" 'BEGIN { if (v == "NaN") print "n/a"; else printf "%.3f%%", v * 100 }'; }
above() { awk -v v="$1" -v t="$2" 'BEGIN { exit !(v != "NaN" && v + 0 >= t + 0) }'; }

ready_replicas() {
  k -n "${NAMESPACE}" get deployment demo-app -o json | jq -r '.status.readyReplicas // 0'
}

snapshot() {
  # one line: error ratio 5m | budget remaining | ready replicas
  printf '%s|%s|%s\n' \
    "$(prom "slo:sli_error:ratio_rate5m${SLO_SELECTOR}")" \
    "$(prom "slo:error_budget:remaining_ratio${SLO_SELECTOR}")" \
    "$(ready_replicas)"
}

workflow_state() {
  # Completed | Aborted | Running | Missing
  local wf nodes
  wf="$(k -n "${NAMESPACE}" get workflow "${WORKFLOW}" -o json 2> /dev/null)" || { echo Missing; return; }
  nodes="$(k -n "${NAMESPACE}" get workflownodes -l "chaos-mesh.org/workflow=${WORKFLOW}" -o json)"
  if jq -e '[.items[].status.conditions[]? | select(.type == "Aborted" and .status == "True")] | length > 0' \
    <<< "${nodes}" > /dev/null; then
    echo Aborted
  elif jq -e '[.status.conditions[]? | select(.type == "Accomplished" and .status == "True")] | length > 0' \
    <<< "${wf}" > /dev/null; then
    echo Completed
  else
    echo Running
  fi
}

active_step() {
  # Experiments with chaos injected and not yet finished, e.g. "latency"
  k -n "${NAMESPACE}" get workflownodes -l "chaos-mesh.org/workflow=${WORKFLOW}" -o json |
    jq -r '[.items[]
            | select(any(.status.conditions[]?; .type == "ChaosInjected" and .status == "True"))
            | select(all(.status.conditions[]?; .type != "Accomplished" or .status != "True"))
            | .spec.templateName] | if length == 0 then "-" else join(",") end'
}

CLEANED=false
cleanup() {
  ${CLEANED} && return
  CLEANED=true
  log "cleanup: workflow, chaos objects, load"
  k -n "${NAMESPACE}" delete workflow "${WORKFLOW}" --ignore-not-found --wait=false > /dev/null || true
  k -n "${NAMESPACE}" delete podchaos,networkchaos,stresschaos --all --ignore-not-found > /dev/null || true
  k -n "${NAMESPACE}" delete pod,networkpolicy -l platform-lab/game-day=true --ignore-not-found > /dev/null || true
}
trap cleanup EXIT
trap 'log "interrupted"; RESULT="Interrupted by operator"; exit 130' INT TERM

# ---- 1. Pre-flight ----------------------------------------------------------
log "pre-flight on context ${CONTEXT}"
chaos_ready="$(k -n chaos-mesh get pods -o json |
  jq '[.items[] | select(all(.status.conditions[]?; .type != "Ready" or .status == "True"))] | length')"
[[ "${chaos_ready}" -gt 0 ]] || die "no ready Chaos Mesh pods in namespace chaos-mesh"
replicas="$(ready_replicas)"
[[ "${replicas}" -ge 2 ]] || die "demo-app has ${replicas} ready replicas; need >= 2 or pod-kill is an outage"
k get --raw "${PROM_PROXY}?query=up" | jq -e '.status == "success"' > /dev/null ||
  die "Prometheus did not answer through the service proxy"
if k -n "${NAMESPACE}" get workflow "${WORKFLOW}" > /dev/null 2>&1; then
  die "workflow ${WORKFLOW} already exists; delete it or wait for it to finish"
fi

if ! ${ASSUME_YES}; then
  read -r -p "Run the demo-app game day on '${CONTEXT}'? Type the context name to confirm: " answer
  [[ "${answer}" == "${CONTEXT}" ]] || die "not confirmed"
fi

STARTED="$(date -u +%FT%TZ)"
RESULT="Completed"
TIMELINE=""
MAX_ERR="NaN"

# ---- 2. Load + steady state ---------------------------------------------------
log "starting load"
k apply -f "${LOAD_FILE}" > /dev/null
k -n "${NAMESPACE}" wait --for=condition=Ready pod/game-day-load --timeout=120s > /dev/null
log "recording steady state for ${STEADY_SECONDS}s"
sleep "${STEADY_SECONDS}"
IFS='|' read -r BEFORE_ERR BEFORE_BUDGET BEFORE_READY <<< "$(snapshot)"
P99_QUERY='histogram_quantile(0.99, sum by (le) (rate(traces_spanmetrics_latency_bucket{service="demo-app"}[5m])))'
BEFORE_P99="$(prom "${P99_QUERY}")"
above "${BEFORE_ERR}" "${THRESHOLD}" && die "steady state is already burning budget ($(pct "${BEFORE_ERR}")); not starting"

# ---- 3 + 4. Experiments under the SLO guard -------------------------------------
log "starting workflow ${WORKFLOW}"
k create -f "${WORKFLOW_FILE}" > /dev/null
failures=0
deadline=$(($(date +%s) + MAX_MINUTES * 60))
while true; do
  sleep "${INTERVAL}"
  IFS='|' read -r err budget ready <<< "$(snapshot)"
  state="$(workflow_state)"
  step="$(active_step)"
  TIMELINE+="| $(date -u +%H:%M:%S) | ${step} | $(pct "${err}") | $(pct "${budget}") | ${ready} | ${state} |"$'\n'
  log "step=${step} err5m=$(pct "${err}") budget=$(pct "${budget}") ready=${ready} workflow=${state}"
  if [[ "${err}" != "NaN" ]] && { [[ "${MAX_ERR}" == "NaN" ]] || above "${err}" "${MAX_ERR}"; }; then
    MAX_ERR="${err}"
  fi

  if above "${err}" "${THRESHOLD}"; then
    failures=$((failures + 1))
    if [[ "${failures}" -ge "${FAILURES_TO_ABORT}" ]]; then
      RESULT="Aborted by runner: 5m error ratio >= $(pct "${THRESHOLD}") ${FAILURES_TO_ABORT} times in a row"
      log "${RESULT}"
      break
    fi
  else
    failures=0
  fi
  case "${state}" in
    Completed) break ;;
    Aborted) RESULT="Aborted by the workflow's SLO StatusCheck"; log "${RESULT}"; break ;;
    Missing) RESULT="Workflow disappeared (deleted by someone else?)"; log "${RESULT}"; break ;;
  esac
  if [[ "$(date +%s)" -ge "${deadline}" ]]; then
    RESULT="Aborted by runner: workflow still running after ${MAX_MINUTES} minutes"
    break
  fi
done
cleanup

# ---- 5. Report --------------------------------------------------------------------
IFS='|' read -r AFTER_ERR AFTER_BUDGET AFTER_READY <<< "$(snapshot)"
AFTER_P99="$(prom "${P99_QUERY}")"
FINISHED="$(date -u +%FT%TZ)"
if [[ "${MAX_ERR}" != "NaN" ]] && ! above "${MAX_ERR}" 0.005; then
  AVAILABILITY="Held: peak 5m error ratio $(pct "${MAX_ERR}") stayed under the 0.5% SLO"
elif [[ "${MAX_ERR}" == "NaN" ]]; then
  AVAILABILITY="Unknown: no SLI data (is the load running and Tempo's metrics generator up?)"
else
  AVAILABILITY="Not held: peak 5m error ratio $(pct "${MAX_ERR}") went over the 0.5% SLO"
fi
mkdir -p "$(dirname "${OUT}")"
cat > "${OUT}" << EOF
# Game day run: demo-app, $(date -u +%F)

Generated by \`scripts/game-day/run.sh\`. Plan and hypotheses:
[2026-12-demo-app-plan.md](2026-12-demo-app-plan.md). Fill in the human sections at the end.

## Summary
| | |
|---|---|
| Cluster (kube context) | \`${CONTEXT}\` |
| Started / finished (UTC) | ${STARTED} / ${FINISHED} |
| Result | ${RESULT} |
| Availability (H1-H3) | ${AVAILABILITY} |
| Abort threshold | 5m error ratio >= $(pct "${THRESHOLD}"), ${FAILURES_TO_ABORT} samples in a row |

## Steady state vs after
| Signal | Before | After |
|---|---|---|
| 5m error ratio | $(pct "${BEFORE_ERR}") | $(pct "${AFTER_ERR}") |
| Error budget left (30d) | $(pct "${BEFORE_BUDGET}") | $(pct "${AFTER_BUDGET}") |
| Latency p99 (s) | ${BEFORE_P99} | ${AFTER_P99} |
| Ready replicas | ${BEFORE_READY} | ${AFTER_READY} |

## Timeline (one sample every ${INTERVAL}s)
| Time (UTC) | Active experiment | 5m error ratio | Budget left | Ready | Workflow |
|---|---|---|---|---|---|
${TIMELINE}
## Observations (human)
- H1 pod-kill: replacement Ready in __ s? Errors seen?
- H2 latency: p99 change in Grafana / Tempo service graph?
- H3 CPU: HPA scale-out time? Did Karpenter add a node?
- Alerts that fired, and whether their runbook helped:

## Follow-up actions
| Action | Owner | Due |
|---|---|---|
| | | |
EOF
log "report written to ${OUT}"
[[ "${RESULT}" == "Completed" ]] || exit 2
