# AKS Azure DevOps Project

A small three-part web app (frontend, API, Redis) running on Azure Kubernetes Service. The
infrastructure is built with reusable Terraform modules, the app is deployed by a GitHub Actions
pipeline that logs in to Azure without any stored password, and the cluster is monitored with
Prometheus and Grafana. I built it step by step to learn cloud and DevOps engineering end to end.

**What it demonstrates**
- Infrastructure as Code: Terraform modules (registry, cluster), dev and prod environments, remote state
- Containers: Dockerfiles, non-root images, images built for the right CPU architecture
- Kubernetes: Deployments, Services, probes, resource limits, autoscaling (HPA), Gateway API
- CI/CD: build, push, and deploy on every push to `main`, using OIDC and least-privilege roles
- Observability: Prometheus and Grafana dashboards showing the autoscaler at work
- Cost awareness: free-tier control plane, stop and destroy workflow, no idle resources

## Architecture
(paste the diagram from above here)

## Repository Structure
```
.
├── app/                 # api (Flask), frontend (NGINX), docker-compose.yml
├── k8s/                 # Kubernetes manifests: namespace, redis, api, frontend, gateway, hpa
├── terraform/
│   ├── modules/         # acr, aks
│   └── environments/    # dev (applied), prod (planned only)
├── monitoring/          # Helm values for kube-prometheus-stack
├── .github/workflows/   # CI/CD pipeline
└── docs/                # screenshots
```

## The Application
A small visit counter made of three containers:
- **frontend**: NGINX serving a web page, forwarding `/api/` requests to the API
- **api**: Python (Flask + Gunicorn); counts visits and reports which container served the request
- **redis**: stores the counter

### Run locally
```bash
cd app
docker compose up --build
```
Then open http://localhost:8080

## Tech Stack
Azure (AKS, ACR), Kubernetes, Docker, Terraform, GitHub Actions, Prometheus, Grafana, Helm 

## Project Status
- [x] Repo structure
- [x] App and containers
- [x] Container registry (ACR) and images
- [x] AKS cluster
- [x] Kubernetes deployment
- [x] Ingress, autoscaling, health checks
- [x] Terraform modules
- [x] CI/CD pipeline
- [x] Monitoring and security

## Azure Setup (manual, Learning Path)
First pass: resources created by hand with the Azure CLI to learn what each piece does.
A later step replaces this with Terraform.

Prerequisites: Azure CLI, kubectl, Docker Desktop, and `az login`.

## Infrastructure as Code (Terraform)
The same environment, defined as code and built with reusable modules.

```
terraform/
├── modules/
│   ├── acr/   # container registry
│   └── aks/   # AKS cluster, registry pull permission, Gateway API
└── environments/
    ├── dev/   # applied
    └── prod/  # same modules, own state and names (plan only; see below)
```

- **Remote state** lives in an Azure Storage account in its own resource group, one state file per environment.
- **Modules** take inputs (names, node count, VM size) and return outputs (registry ID), so `dev` and
  `prod` reuse identical code with different values.
- Secrets and local values stay out of Git: `terraform.tfvars` is ignored and
  `terraform.tfvars.example` is the template. The subscription ID comes from `ARM_SUBSCRIPTION_ID`.

### Deploy
```bash
export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)
cd terraform/environments/dev
cp terraform.tfvars.example terraform.tfvars   # fill in your values
terraform init
terraform plan
terraform apply
```
`prod` is defined and validated, but not applied: a second cluster would exceed the
vCPU quota and the cost of this learning project.

### Tear down
```bash
terraform destroy
```
```bash
RG=rg-aks-project
LOCATION=northeurope
ACR_NAME=<globally-unique-name>
AKS_NAME=aks-project-dev

# Resource group and container registry
az group create --name $RG --location $LOCATION
az acr create --resource-group $RG --name $ACR_NAME --sku Basic

# Build for amd64 and push to the registry
az acr login --name $ACR_NAME
docker buildx build --platform linux/amd64 -t $ACR_NAME.azurecr.io/api:v1 --push ./app/api
docker buildx build --platform linux/amd64 -t $ACR_NAME.azurecr.io/frontend:v1 --push ./app/frontend
```
Cluster (in progress; the VM size must be one your subscription allows and has quota for):

```bash
az aks create --resource-group $RG --name $AKS_NAME --node-count 1 \
  --node-vm-size Standard_EC2as_v5 --tier free --generate-ssh-keys --attach-acr $ACR_NAME
az aks get-credentials --resource-group $RG --name $AKS_NAME
```

## CI/CD (GitHub Actions)
`.github/workflows/deploy.yml` builds and deploys on every push to `main` that changes `app/` or `k8s/`.
Pull requests only build the images.

- **No stored passwords:** the workflow logs in to Azure with OIDC (workload identity federation).
  An Entra ID app has a federated credential that trusts only this repository's `main` branch, and
  its roles are limited to `AcrPush` on the registry and cluster-user access on the cluster.
- **Traceable releases:** images are tagged with the short commit SHA.
- **Safe rollouts:** the pipeline waits for `kubectl rollout status` and fails if pods don't become healthy.
- GitHub secrets: `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`.
  Repository variables: `ACR_NAME`, `RESOURCE_GROUP`, `CLUSTER_NAME`.

## Monitoring (Prometheus + Grafana)
Installed with Helm (`kube-prometheus-stack`), tuned for a small AKS cluster in `monitoring/values.yaml`.
Control-plane scrapes (etcd, scheduler, controller manager, kube-proxy) are disabled because AKS manages them.

```bash
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
  --namespace monitoring --create-namespace -f monitoring/values.yaml
kubectl port-forward -n monitoring svc/monitoring-grafana 3000:80
```

![Grafana dashboard during a load test](docs/grafana-autoscaling.png)
![Grafana dashboard idle](docs/grafana-idle.png)

Under load the API's CPU rises and the HorizontalPodAutoscaler adds replicas, visible in the graphs.

## Security Practices
- No stored cloud credentials: the pipeline logs in with OIDC, trusted only for this repo's `main` branch.
- Least privilege: the pipeline identity has only `AcrPush` on the registry and cluster-user access on the cluster.
- The cluster pulls images through a managed identity role (`AcrPull`), and the registry's admin user is off.
- Containers run as a non-root user, with resource requests and limits and health probes.
- Terraform state is in a private storage account with public blob access disabled and TLS 1.2 or higher.
- Secrets and local values stay out of Git (`.gitignore`, `terraform.tfvars.example`).

## Cost Notes
- The AKS control plane is on the free tier; the worker node VMs are billed for every hour they run.
- Pause the cluster when not in use: `az aks stop --resource-group $RG --name $AKS_NAME`
  (resume with `az aks start`).
- Delete everything when finished: `az group delete --name $RG --yes`

## How to Deploy
## Deploy to Kubernetes
Manifests live in `k8s/`: namespace, Redis, API (2 replicas), and frontend, each with a Service.

```bash
kubectl apply -f k8s/
kubectl get pods -n aks-demo
kubectl port-forward -n aks-demo svc/frontend 8080:80
```
Open http://localhost:8080. The "Served by" line alternates between API pods, showing the
Service load-balancing across replicas. Deleting a pod shows the Deployment recreating it.

Note: Redis has no persistent storage yet, so the counter resets if its pod restarts.

## Public Access, Health Checks, Autoscaling
- **Gateway API** (`approuting-istio`) exposes the frontend on a public IP. NGINX Ingress was
  not used because the community ingress-nginx project was retired in March 2026.
- **Probes**: readiness and liveness probes on every pod; resource requests and limits set.
- **Autoscaling**: a HorizontalPodAutoscaler scales the API between 2 and 5 pods at 50% CPU.

```bash
az aks update --resource-group $RG --name $AKS_NAME --enable-gateway-api --enable-app-routing-istio
kubectl apply -f k8s/
kubectl get gateway web-gateway -n aks-demo
```

## What I Learned
Real problems hit while building this, and how I solved them:
- **Region not accepting new customers:** West Europe refused new resources for my subscription.
  Switched to North Europe.
- **ACR Tasks blocked:** `az acr build` is not permitted on every subscription, so images are
  built locally with `docker buildx` and pushed to the registry.
- **Apple-chip laptops build arm64 images, AKS nodes need amd64:** fixed by building with
  `--platform linux/amd64`.
- **VM size not allowed or no quota:** a VM size has to pass two checks, being available to the
  subscription in that region and having vCPU quota for its family. Checked allowed sizes and
  `az vm list-usage` to pick one that passes both.
  **Self-healing feauture witnessed:** Really interesting how i saw a new pod get created immediately after i deleted one, a new one was spun up rather quickly to keep the application always running and at the desired 2 nodes.
  - Researched current guidance before choosing an ingress and found ingress-nginx retired, so I used the AKS Gateway API implementation instead.
- **Autoscaler stuck on `<unknown>`:** the HorizontalPodAutoscaler showed `cpu: <unknown>/50%` and never
  scaled. `kubectl describe hpa` gave the reason: `missing request for cpu`. The updated manifests with
  resource requests were in the repo but had not been applied to the cluster, so the pods had no CPU
  request to measure a percentage against. Applying the manifests fixed it, and I confirmed it with
  `kubectl get deployment api -o jsonpath='{.spec.template.spec.containers[0].resources}'`.
  Lesson: autoscaling percentages are relative to requests, and a file in Git is not the same as
  what is running in the cluster.
- **Gateway pod stuck in `Pending`:** the single node had no room for the extra Gateway API pods.
  `kubectl describe pod` showed insufficient CPU, so I scaled the node pool to 2 nodes.
  - **Terraform apply failed halfway (`HTTP response was nil; connection may have been reset`):** a network
  drop interrupted creating the container registry after the cluster was already built. Terraform
  state records what was completed, so the fix was to check whether the registry actually existed in
  Azure (`az acr show`), import it into state if it did, and rerun `terraform apply`, which only
  created the missing pieces. Lesson: a failed apply is not a broken environment, and state
  versus reality is what you check first.
  - **Terraform apply failed halfway (`HTTP response was nil; connection may have been reset`):** a network
  drop interrupted creating the registry after the cluster was built. Terraform state records what was
  completed, so I checked whether the registry existed in Azure (`az acr show`), imported it if so,
  and reran `apply`, which created only the missing pieces. Lesson: a failed apply is not a broken
  environment; compare state with reality first.
- **Perpetual plan diff on node pool upgrade settings:** Azure fills in default `upgrade_settings`, so
  `terraform plan` kept proposing a change. I wrote the observed values into the module so the plan
  reads "No changes."
  - **OIDC subject format changed:** GitHub now issues an immutable `sub` claim that includes owner and
  repository IDs (`repo:OWNER@ID/REPO@ID:ref:refs/heads/main`) for repositories created after
  July 15, 2026. Older tutorials show the name-only format, so I looked up the IDs through the GitHub
  API and built the federated credential from the current docs.
  - **Pushing 100 MB of Terraform plugins by accident:** the repo had no `.gitignore`, so `git add .`
  committed `.terraform/` (the downloaded provider binaries, hundreds of MB). The push failed with
  `HTTP 408`. I found the culprits with `git rev-list --objects | git cat-file --batch-check`,
  reset the unpushed commits (`git reset origin/main`, which keeps files on disk), added a proper
  `.gitignore`, and recommitted. Lesson: create `.gitignore` before the first `git add .`, and
  check `git status` and `git diff --cached --name-only` before every commit.
  - **Grafana kept dropping connections (`lost connection to pod`):** my `kubectl port-forward` to Grafana
  worked for a few minutes and then failed with `connection reset by peer` followed by endless
  `Timeout occurred` errors. The tunnel was fine; the pod behind it was being restarted.
  `kubectl get pod ... -o jsonpath` on the container statuses showed the reason `OOMKilled`:
  Grafana (and its sidecar containers, which are not covered by `grafana.resources` in the Helm
  chart) hit the memory limit I had set in `monitoring/values.yaml`. I raised Grafana's limit to
  512Mi, set separate requests and limits for the sidecars, applied it with `helm upgrade`, and
  reopened the port-forward (a port-forward does not reconnect after a pod restarts).
  Lesson: `OOMKilled` means a memory limit is too low, tuning limits needs real usage data
  (`kubectl top pods`, Grafana itself), and every container in a pod needs its own limits.

  ## What I'd Do Next
- Run `terraform plan` on pull requests and `apply` behind a manual approval
- Move the pipeline's Entra identity into Terraform too
- Give Redis persistent storage, or switch to Azure Cache for Redis
- Add a domain name and HTTPS (hostnames on the HTTPRoute, certificates)
- Add Kubernetes network policies and keep secrets in Key Vault
- Scan images for vulnerabilities in the pipeline
- Add alert rules in Prometheus