# payments-platform

[![CI](https://github.com/niraev/payments-platform/actions/workflows/ci.yml/badge.svg)](https://github.com/niraev/payments-platform/actions/workflows/ci.yml)

Runs my Go payment services on Kubernetes, with monitoring and alerts that are tested by breaking things on purpose. The AWS setup for the same services is written in Terraform.

**What is real and what isn't:** every push starts a real Kubernetes cluster in CI, deploys everything, makes a purchase and runs the failure drill below. The AWS part is checked and planned against a pretend AWS, but **it has never been applied to a real account**, because that costs money every hour.

```mermaid
flowchart LR
    subgraph payments["namespace: payments"]
        R[risk<br/>1 pod]
        I[installments<br/>2 pods]
        L[ledger<br/>2 pods]
        DB[(Postgres<br/>one database per service)]
        M[merchant<br/>receives webhooks]
        I --> DB
        L --> DB
        I -->|signed webhook| M
    end
    subgraph monitoring["namespace: monitoring"]
        P[Prometheus<br/>7 alerts] --> G[Grafana]
    end
    P -.->|metrics port only| R & I & L
```

The services are [go-checkout-risk](https://github.com/niraev/go-checkout-risk), [go-installments-api](https://github.com/niraev/go-installments-api) and [go-ledger](https://github.com/niraev/go-ledger). They are built from their own repositories at the exact commits in `services.env`.

## The drill

An alert that nobody has seen fire is only a guess. So `make drill` breaks the running system, waits for the alert, repairs it, and waits until it is quiet again. This is the output of a CI run:

```
1) Someone changes a balance directly in the database
  LedgerIsWrong fired after 44s
  "The books don't add up (drifted_accounts: 1)"
  repaired, LedgerIsWrong is quiet again
2) A store's server goes down
  WebhooksGivenUp fired after 51s
  "1 webhooks were never delivered, so a store doesn't know about a payment"
  repaired, WebhooksGivenUp is quiet again
3) The risk service disappears
  ServiceDown fired after 43s
  "No pod of risk is answering"
  repaired, ServiceDown is quiet again
```

The other four alerts (many errors, slow requests, fraud check down, books not checked) are tested with made-up metrics in `monitoring/alerts_test.yml`. That file also checks the opposite: a healthy system raises nothing, and one pod of two going down is not an outage.

![Grafana dashboard after the drill: all services answering, no open alerts, and the webhook that was given up and then repaired](docs/dashboard.png)

This picture was taken by CI after the drill. The green bump at the bottom right is the webhook from step 2: given up, then sent again.

## Decisions

- **Alerts about money, not only about servers.** All pods can be healthy while the books are wrong. `LedgerIsWrong` pages someone right away, because books that don't add up never fix themselves.
- **Two kinds of urgency.** `page` wakes somebody up. `ticket` can wait until morning. Each alert says what is wrong in plain words and where to look first.
- **Health checks don't touch the database.** If Postgres is down, restarting every pod would only add to the problem.
- **The risk service runs as one pod.** It keeps reserved credit in memory, so two pods could both give out the same credit. Its update strategy stops the old pod before starting the new one, which means a few seconds without it. Moving that data to Postgres would remove the limit.
- **Closed by default.** Pods refuse all traffic except what a rule allows. The smoke test tries the forbidden connections and expects them to fail, and first tries an allowed one, so that "closed" means something.
- **No root, no extra rights.** Containers can't write to their own disk or gain privileges, and the cluster rejects pods that ask for more.
- **No CPU limits.** They slow a service down even when the machine is idle. Memory has a limit, because one leaking pod would take the others with it.

## AWS

`terraform/` describes a network in three zones, an EKS cluster in Auto Mode, one RDS Postgres per service, and image repositories.

- Databases have no public address. The only rule that lets anyone in names the cluster's security group.
- AWS creates and changes the database passwords. They are never in the Terraform state.
- `production = true` adds a standby in a second zone, 30 days of backups and protection against deletion. The default is the cheap version.
- Opening the Kubernetes API to `0.0.0.0/0` is refused before anything is planned.

`terraform test` checks these rules on every push without an AWS account.

## Run it

You need Docker, [kind](https://kind.sigs.k8s.io), kubectl and jq, and about 4 GB of free memory.

```bash
make up              # build, start a cluster, deploy
make smoke           # one purchase through all services, then the closed doors
make drill           # break things, about 5 minutes
make grafana         # dashboard on http://localhost:3000
make down

make lint test-alerts test-terraform   # no cluster needed
```

## Layout

```
k8s/base/       the three services and the network rules
k8s/local/      Postgres, a pretend store and throwaway passwords, for kind
k8s/aws/        the same services with images from ECR
monitoring/     Prometheus, alerts and their tests, Grafana dashboard
terraform/      AWS network, cluster, databases, image repositories
scripts/        smoke test and drill
```

## Limits

- The services don't call each other yet. The smoke test plays the checkout: it asks risk, creates the order and posts to the ledger.
- Alerts are shown in Prometheus and Grafana. Nothing sends them to a phone, because there is no Alertmanager.
- On AWS two steps are still missing: copying the database passwords from Secrets Manager into the cluster, and a way in from the internet (load balancer, domain, certificate).
- Prometheus keeps two days of data and loses it when its pod restarts.

Built by [Mert Tellioglu](https://github.com/niraev), working AI-first with Claude Code.
