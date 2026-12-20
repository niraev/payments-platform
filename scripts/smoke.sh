#!/usr/bin/env bash
# One $100 purchase through all three services, then the safety checks.
source "$(dirname "$0")/lib.sh"
RUN=$(date +%s)

forward payments risk 80 18081
forward payments installments 80 18082
forward payments ledger 80 18083
forward monitoring prometheus 9090 19090

send() { curl -s "$1" -H "Idempotency-Key: ${3:-none}-$RUN" -d "$2"; }

echo "A purchase"
check "risk approves it" \
  "$(send localhost:18081/decisions "{\"order_id\":\"$RUN\",\"customer_id\":\"ada\",\"amount_cents\":100}")" '"outcome":"approve"'
order=$(send localhost:18082/orders '{"customer_id":"ada","total_cents":10000,"currency":"USD"}' order)
check "it is split into four payments" "$(jq -c '[.installments[].amount_cents]' <<<"$order")" '[2500,2500,2500,2500]'
for account in receivable:asset merchant:liability fees:revenue; do
  send localhost:18083/accounts "{\"id\":\"${account%:*}:$RUN\",\"type\":\"${account#*:}\",\"currency\":\"USD\"}" >/dev/null
done
entry() { printf '{"account_id":"%s:%s","side":"%s","amount_cents":%s}' "$1" "$RUN" "$2" "$3"; }
check "the ledger books it" \
  "$(send localhost:18083/transactions "{\"description\":\"order\",\"entries\":[$(entry receivable debit 10000),$(entry merchant credit 9400),$(entry fees credit 600)]}" order)" '"id"'
check "the books add up" "$(curl -s localhost:18083/trial-balance)" '"ok":true'

id=$(jq -r .id <<<"$order")
received() { kube -n payments logs deployment/merchant | grep -q "$id"; }
wait_until 30 received || { echo "FAILED  the store got no webhook" >&2; exit 1; }
echo "ok  the store received a signed webhook"

echo "Monitoring"
all_up() { [[ $(query 'sum(up{job="payments"})') == 5 ]]; }
wait_until 60 all_up || { echo "FAILED  Prometheus sees $(query 'sum(up{job="payments"})') of 5 pods" >&2; exit 1; }
echo "ok  Prometheus reads all 5 pods"

echo "Closed doors"
# try <namespace> <host> <port>: starts a small pod there, prints open or closed
try() {
  local pod="try-$RANDOM"
  kube -n "$1" apply -f - >/dev/null <<YAML
apiVersion: v1
kind: Pod
metadata: {name: $pod}
spec:
  restartPolicy: Never
  automountServiceAccountToken: false
  securityContext: {runAsNonRoot: true, runAsUser: 70, seccompProfile: {type: RuntimeDefault}}
  containers:
    - name: try
      image: postgres:16-alpine
      command: [sh, -c, "nc -z -w 3 $2 $3 && echo open || echo closed"]
      securityContext: {allowPrivilegeEscalation: false, capabilities: {drop: [ALL]}}
YAML
  kube -n "$1" wait pod "$pod" --for 'jsonpath={.status.phase}=Succeeded' --timeout 60s >/dev/null
  kube -n "$1" logs "$pod"
  kube -n "$1" delete pod "$pod" --wait=false >/dev/null
}
# The first one must be open, or "closed" below would prove nothing.
check "a pod in payments reaches the ledger" "$(try payments ledger 80)" open
check "a pod outside payments does not" "$(try default ledger.payments 80)" closed
check "a pod that isn't one of the services can't reach the database" "$(try payments postgres 5432)" closed
