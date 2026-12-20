# Shared by the scripts in this folder.
set -euo pipefail

kube() { kubectl --context kind-payments "$@"; }

# forward <namespace> <service> <service port> <local port>
forward() {
  kube -n "$1" port-forward "svc/$2" "$4:$3" >/dev/null 2>&1 &
  FORWARDS="${FORWARDS:-} $!"
  for _ in $(seq 50); do
    curl -s -o /dev/null "localhost:$4" && return
    sleep 0.2
  done
  echo "could not reach $2" >&2
  exit 1
}
stop_forwards() { for pid in ${FORWARDS:-}; do kill "$pid" 2>/dev/null || true; done; }
trap stop_forwards EXIT

check() { # check <what> <text> <expected part>
  if [[ "$2" != *"$3"* ]]; then
    printf 'FAILED  %s\n  expected: %s\n  got:      %s\n' "$1" "$3" "$2" >&2
    exit 1
  fi
  echo "ok  $1"
}

# wait_until <seconds> <command...>
wait_until() {
  local end=$((SECONDS + $1))
  shift
  until "$@"; do
    ((SECONDS < end)) || return 1
    sleep 2
  done
}

query() { curl -sG localhost:19090/api/v1/query --data-urlencode "query=$1" | jq -r '.data.result[0].value[1] // "nothing"'; }
