include services.env

KIND   = kind
KUBE   = kubectl --context kind-payments
GITHUB = https://github.com/niraev
PROM   = prom/prometheus:v3.17.0

.PHONY: up images cluster deploy smoke drill grafana lint test-alerts test-terraform down

up: images cluster deploy ## everything: build, start a cluster, deploy

images: ## build the services from their own repositories
	docker build -q -t payments/installments:local $(GITHUB)/go-installments-api.git#$(INSTALLMENTS_REF)
	docker build -q -t payments/ledger:local $(GITHUB)/go-ledger.git#$(LEDGER_REF)
	docker build -q -t payments/risk:local $(GITHUB)/go-checkout-risk.git#$(RISK_REF)

cluster:
	$(KIND) get clusters | grep -qx payments || $(KIND) create cluster --config k8s/local/kind.yaml --wait 2m

deploy:
	$(KIND) load docker-image --name payments payments/installments:local payments/ledger:local payments/risk:local
	$(KUBE) apply -k k8s/local
	$(KUBE) apply -k monitoring
	$(KUBE) -n payments rollout status statefulset/postgres --timeout 3m
	$(KUBE) -n payments wait deployment --all --for condition=Available --timeout 3m
	$(KUBE) -n monitoring wait deployment --all --for condition=Available --timeout 5m

smoke: ## one purchase through all three services
	./scripts/smoke.sh

drill: ## break things on purpose and wait for the alerts
	./scripts/drill.sh

grafana: ## dashboard on http://localhost:3000
	$(KUBE) -n monitoring port-forward svc/grafana 3000

lint:
	for dir in k8s/local k8s/aws monitoring; do kubectl kustomize $$dir | kubeconform -strict -summary - || exit 1; done
	terraform -chdir=terraform fmt -check -recursive

test-alerts: ## do the alerts fire when they should?
	COPYFILE_DISABLE=1 tar -C monitoring -c . | docker run --rm -i --entrypoint sh $(PROM) -c \
	  'mkdir /tmp/m && cd /tmp/m && tar x && promtool check config prometheus.yml && promtool test rules alerts_test.yml'

test-terraform: ## plans against a pretend AWS, needs no account
	terraform -chdir=terraform init -backend=false
	terraform -chdir=terraform validate
	terraform -chdir=terraform test

down:
	$(KIND) delete cluster --name payments
