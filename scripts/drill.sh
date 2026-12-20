#!/usr/bin/env bash
# Breaks the system on purpose and waits for the right alert, then repairs it.
# An alert nobody has seen fire is only a guess.
source "$(dirname "$0")/lib.sh"
forward payments installments 80 18082
forward payments ledger 80 18083
forward monitoring prometheus 9090 19090

firing() { curl -s localhost:19090/api/v1/alerts | jq -e --arg n "$1" 'any(.data.alerts[]; .labels.alertname == $n and .state == "firing")' >/dev/null; }
quiet() { ! firing "$1"; }
expect() { # expect <alert>
  local start=$SECONDS
  wait_until 180 firing "$1" || { echo "FAILED  $1 did not fire" >&2; exit 1; }
  echo "  $1 fired after $((SECONDS - start))s"
  curl -s localhost:19090/api/v1/alerts | jq -r --arg n "$1" '[.data.alerts[] | select(.labels.alertname == $n)][0].annotations.summary | "  \"" + . + "\""'
}
resolved() {
  wait_until 240 quiet "$1" || { echo "FAILED  $1 did not stop" >&2; exit 1; }
  echo "  repaired, $1 is quiet again"
}
sql() { kube -n payments exec postgres-0 -- psql -qtA -U postgres -d "$1" -c "$2"; }

for alert in LedgerIsWrong WebhooksGivenUp ServiceDown; do
  quiet "$alert" || { echo "$alert is already firing, so this drill would prove nothing" >&2; exit 1; }
done

echo "1) Someone changes a balance directly in the database"
curl -s localhost:18083/accounts -d '{"id":"drill","type":"asset","currency":"USD"}' >/dev/null
sql ledger "UPDATE accounts SET balance_cents = balance_cents + 1 WHERE id = 'drill'"
expect LedgerIsWrong
sql ledger "UPDATE accounts SET balance_cents = balance_cents - 1 WHERE id = 'drill'"
resolved LedgerIsWrong

echo "2) A store's server goes down"
kube -n payments scale deployment/merchant --replicas 0 >/dev/null
kube -n payments wait pod -l app=merchant --for delete --timeout 60s >/dev/null
curl -s localhost:18082/orders -H "Idempotency-Key: drill-$RANDOM$RANDOM" -d '{"customer_id":"ada","total_cents":5000,"currency":"USD"}' >/dev/null
expect WebhooksGivenUp
kube -n payments scale deployment/merchant --replicas 1 >/dev/null
kube -n payments rollout status deployment/merchant >/dev/null
sql installments "UPDATE outbox_events SET status = 'pending', attempts = 0, next_attempt_at = now() WHERE status = 'dead'"
resolved WebhooksGivenUp

echo "3) The risk service disappears"
kube -n payments scale deployment/risk --replicas 0 >/dev/null
expect ServiceDown
kube -n payments scale deployment/risk --replicas 1 >/dev/null
resolved ServiceDown
