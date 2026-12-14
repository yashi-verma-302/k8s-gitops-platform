# K8s GitOps Platform on AWS

An end-to-end platform that takes a bare AWS account to a running, monitored, GitOps-managed Kubernetes cluster:

- **Terraform** provisions the network and EC2 nodes, with remote state in S3 and locking in DynamoDB.
- **Ansible** hardens the Ubuntu hosts and builds a **kubeadm** cluster with containerd and Calico.
- **Argo CD** (app-of-apps) deploys everything else from this repository: Traefik ingress, metrics-server, Prometheus/Grafana and the sample app in `dev` and `prod`.
- **GitHub Actions** tests the app, builds and scans the image, pushes it to GHCR and commits the new tag to Git. Argo CD then rolls it out.

The scope matches what a DevOps engineer with about two years of experience runs at work. It uses real tools wired together the way teams use them, and it fits a small budget.

---

## Architecture

```mermaid
flowchart LR
    dev[Developer] -->|git push| gh[(GitHub repo)]
    gh -->|app/**| ci[GitHub Actions<br/>test · build · Trivy scan]
    ci -->|push image| ghcr[(GHCR)]
    ci -->|commit new tag<br/>values-dev.yaml| gh

    subgraph AWS["AWS · VPC 10.10.0.0/16 (Terraform)"]
      subgraph K8s["kubeadm cluster (Ansible)"]
        m[master<br/>control plane]
        w1[worker-1]
        w2[worker-2]
        argo[Argo CD]
        traefik[Traefik ingress]
        mon[Prometheus + Grafana]
        appdev[inventory-dev]
        appprod[inventory-prod]
      end
    end

    tf[Terraform] -->|VPC, SG, EC2| AWS
    tf -->|renders inventory| ans[Ansible]
    ans -->|harden, kubeadm, bootstrap| K8s
    argo -->|watches| gh
    argo --> traefik & mon & appdev & appprod
    ghcr -->|pull| appdev
    user[User] -->|:30080| traefik --> appdev
```

### How a change reaches the cluster

1. You push a change under `app/`.
2. The `app-ci` workflow runs pytest, builds the image, scans it with Trivy, pushes `ghcr.io/<you>/inventory-api:sha-abc1234`, and commits that tag to `helm/demo-app/values-dev.yaml`.
3. Argo CD sees the commit and auto-syncs `inventory-dev`. The rollout has zero downtime because of `maxUnavailable: 0` and readiness probes.
4. To promote, open a PR that copies the tag into `values-prod.yaml`. After the merge, `inventory-prod` shows **OutOfSync** and you press **Sync** in Argo CD. Prod is manual on purpose.

Nobody runs `kubectl apply` by hand after the first bootstrap. Git is the source of truth, and Argo CD self-heals any drift.

---

## Repository layout

```
.
├── terraform/
│   ├── bootstrap/            # one-time: S3 state bucket + DynamoDB lock table
│   ├── modules/
│   │   ├── network/          # VPC, public subnets in 2 AZs, IGW, routes, security groups
│   │   └── compute/          # Ubuntu 24.04 EC2 master + workers (IMDSv2, encrypted gp3)
│   └── envs/dev/             # wires modules together, renders the Ansible inventory
├── ansible/
│   ├── playbooks/
│   │   ├── site.yml          # full build: harden -> containerd -> kubeadm -> Argo CD
│   │   ├── hardening.yml     # re-apply the Linux baseline only
│   │   └── upgrade-os.yml    # rolling OS patching: drain -> patch -> reboot -> uncordon
│   └── roles/
│       ├── common/           # users, SSH hardening, fail2ban, sysctl, auto security updates
│       ├── containerd/       # kernel modules, swap off, containerd with systemd cgroups
│       ├── k8s_common/       # pkgs.k8s.io repo, kubelet/kubeadm/kubectl (held)
│       ├── k8s_master/       # kubeadm init, Calico CNI, join token, fetch kubeconfig
│       ├── k8s_worker/       # kubeadm join, node labels
│       └── argocd/           # install Argo CD, apply the root app-of-apps
├── argocd/
│   ├── bootstrap/root-app.yaml   # the only manifest applied by hand (Ansible does it)
│   └── apps/                 # everything Argo CD manages (AppProject, Traefik, monitoring, app)
├── helm/demo-app/            # Helm chart: Deployment, Service, Ingress, HPA, PDB, ServiceMonitor
├── app/                      # Flask "inventory API" with /metrics, tests, multi-stage Dockerfile
├── .github/workflows/        # app-ci (build/scan/push/bump), iac-lint (tf, ansible-lint, helm)
├── scripts/                  # smoke test, HPA load test
└── Makefile                  # make up / make destroy / make lint
```

---

## Prerequisites

| Tool | Version used |
|---|---|
| Terraform | 1.6 or newer (AWS provider 6.x) |
| Ansible | ansible-core 2.17 or newer |
| kubectl | matching the cluster (1.36) |
| AWS CLI | v2, configured with an IAM user/role that can manage VPC, EC2, S3 and DynamoDB |

The defaults are region `ap-south-1` (Mumbai), Kubernetes 1.36, Calico v3.33.1 and Argo CD v3.6.6. All of them are variables.

**Cost:** 3 × t3.medium plus EBS costs roughly $3–4 per day. Run `make destroy` when you are done.

---

## Setup

### 0. Fork or clone, and point the repo URLs at your copy

If your GitHub username is not `yashi-verma-302`, replace it in `ansible/inventory/group_vars/all.yml`, `argocd/apps/*.yaml`, `argocd/bootstrap/root-app.yaml` and `helm/demo-app/values.yaml`.

### 1. SSH key and remote state (one time)

```bash
ssh-keygen -t ed25519 -f ~/.ssh/k8s-gitops -N ""

cd terraform/bootstrap
terraform init
terraform apply -var state_bucket_name=<yourname>-tfstate-k8s-gitops
```

Put that bucket name in `terraform/envs/dev/backend.tf`.

### 2. Infrastructure

```bash
cd terraform/envs/dev
cp terraform.tfvars.example terraform.tfvars
# set admin_cidrs to your IP: curl -s ifconfig.me
terraform init
terraform apply
```

This creates the VPC, security groups and 3 EC2 instances. It also writes `ansible/inventory/hosts.ini` with the real IPs.

### 3. Cluster and GitOps bootstrap

```bash
cd ansible
ansible-galaxy collection install -r requirements.yml
ansible-playbook playbooks/site.yml
```

This takes about 10 minutes. When it finishes, `./kubeconfig` exists at the repo root and points at the master's public IP.

```bash
export KUBECONFIG=$PWD/kubeconfig     # from repo root
kubectl get nodes
```

### 4. Argo CD

```bash
make argocd-password
make argocd-ui            # https://localhost:8080  user: admin
```

You should see `root`, `traefik`, `metrics-server`, `kube-prometheus-stack`, `inventory-dev` (auto-synced) and `inventory-prod` (OutOfSync until you sync it).

### 5. First image

Push any change under `app/`, or re-run the `app-ci` workflow. Then make the GHCR package **public** (GitHub, then Packages, then inventory-api, then Package settings). The cluster can then pull it without an imagePullSecret.

### 6. Verify

```bash
./scripts/smoke-test.sh
make grafana-ui           # http://localhost:3000  admin / change-me
./scripts/load-test.sh    # in another terminal: kubectl -n inventory-dev get hpa -w
```

### 7. Tear down

```bash
make destroy
```

---

## Design decisions (and the trade-offs, for interviews)

| Decision | Why | What I would change in production |
|---|---|---|
| kubeadm on EC2 instead of EKS | Shows Linux and Kubernetes internals: CNI, kubelet, certs, join tokens, cgroups. It also costs less. | EKS or a managed control plane with 3 masters behind an NLB. |
| Terraform generates the Ansible inventory | Removes manual copy-paste between tools, so there is one source of truth. | The `amazon.aws.aws_ec2` dynamic inventory plugin with tag filters. |
| App-of-apps with `prune` and `selfHeal` | Bootstrapping becomes one `kubectl apply`. Drift is reverted automatically. | ApplicationSets for many clusters or environments, plus SSO/RBAC for Argo CD. |
| Dev auto-sync, prod manual sync | Fast feedback in dev and a human gate for prod. | Argo CD sync windows, or Argo Rollouts for canary releases. |
| CI commits the image tag to Git | Every deployment is a reviewable, revertible Git commit. | Argo CD Image Updater, or a separate config repo. |
| Public subnets plus SG allow-lists | Keeps cost low because there is no NAT Gateway. | Private subnets, NAT, a bastion or SSM Session Manager, and an NLB for ingress. |
| Hard-coded Grafana password | Keeps the lab simple. | External Secrets Operator with AWS Secrets Manager, or Sealed Secrets. |

---

## Troubleshooting

| Symptom | Check |
|---|---|
| Nodes stay `NotReady` | `kubectl -n kube-system get pods -l k8s-app=calico-node`. The SG must allow all traffic between nodes, and `source_dest_check` must be false. |
| `kubeadm init` fails on preflight | Swap must be off (`free -h`), `br_netfilter` must be loaded, and containerd must use `SystemdCgroup = true`. |
| Pods stuck in `ImagePullBackOff` | The GHCR package is still private, or CI hasn't pushed the first tag yet. |
| Argo CD app `OutOfSync` forever | Look at the diff in the UI. Fields that controllers mutate may need `ignoreDifferences`. |
| `kube-prometheus-stack` sync error about annotation size | `ServerSideApply=true` must be set. It already is in `monitoring.yaml`. |
| HPA shows `<unknown>` | metrics-server isn't ready: `kubectl top nodes`. |

---

## Resume bullets

Pick 3 or 4 of these and adjust the numbers to what you actually measured.

- Built an end-to-end **GitOps platform on AWS** using **Terraform**, **Ansible**, **kubeadm** and **Argo CD**. It takes an empty account to a monitored 3-node Kubernetes cluster in about 15 minutes with one command (`make up`).
- Wrote modular **Terraform** (VPC, multi-AZ subnets, security groups, EC2) with **S3 remote state and DynamoDB locking**. Terraform renders the Ansible inventory, so there is no manual hand-off between provisioning and configuration.
- Wrote idempotent **Ansible roles** to harden Ubuntu 24.04 (SSH key-only, fail2ban, sysctl, unattended upgrades) and bootstrap Kubernetes (containerd, kubeadm, Calico). Added a **rolling OS-patching playbook** that drains and uncordons nodes one at a time with zero app downtime.
- Implemented the **Argo CD app-of-apps** pattern with AppProjects. Dev auto-syncs with self-heal and prune, and prod is promoted by PR and synced manually.
- Built a **GitHub Actions** pipeline that runs tests, builds a multi-stage non-root image, **scans it with Trivy**, pushes to GHCR and commits the image tag to Git. Deployments are fully traceable and can be rolled back with `git revert`.
- Packaged the service as a **Helm chart** with readiness and liveness probes, an **HPA**, a PodDisruptionBudget, topology spread and a restricted securityContext. It is monitored with **Prometheus and Grafana** through a ServiceMonitor.

---

## Interview talking points

- **What happens if someone edits a Deployment with kubectl?** Argo CD's `selfHeal` reverts it to the state in Git within about 3 minutes.
- **How do you roll back?** Run `git revert` on the tag-bump commit, and Argo CD syncs the previous image. In an emergency, use History and Rollback in Argo CD.
- **Why `source_dest_check = false`?** Pod traffic leaves a node with pod IPs, not the node IP, and AWS drops that by default.
- **Why hold the kube packages?** So that `apt upgrade` or unattended-upgrades never bumps kubelet by accident. Kubernetes upgrades are a deliberate `kubeadm upgrade` procedure.
- **How is Terraform state protected?** Through versioned, encrypted S3 with a public access block, and DynamoDB locking so two applies can't run at once.
- **What would you add next?** See the right-hand column of the design decisions table: EKS or HA masters, private subnets, External Secrets, Argo Rollouts, and alerting to Slack.
