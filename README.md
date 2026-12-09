# DevOps Bootcamp Final Project: Trust Me, I'm a DevOps Engineer

| | URL |
|---|---|
| **Application** | [https://web.ikhwannaufal.my](https://web.ikhwannaufal.my) |
| **Monitoring (Grafana)** | [https://monitoring.ikhwannaufal.my](https://monitoring.ikhwannaufal.my) |
| **Repository** | [https://github.com/ikhwannaufal/devops-bootcamp-project](https://github.com/ikhwannaufal/devops-bootcamp-project) |
| **This page (GitHub Pages)** | [https://docs.ikhwannaufal.my](https://docs.ikhwannaufal.my) (also [ikhwannaufal.github.io/devops-bootcamp-project](https://ikhwannaufal.github.io/devops-bootcamp-project/), which redirects there) |


## Contents

[Overview](#overview) · [Architecture](#architecture) · [Repository layout](#repository-layout) · [Prerequisites](#prerequisites) · [Step by step](#step-by-step) · [Evidence](#evidence) · [Bonus](#bonus) · [Daily routine](#daily-routine) · [Troubleshooting](#troubleshooting)

## Overview

The project deploys the [Infratify/ship](https://github.com/Infratify/ship) web app (a Vite + Three.js spaceship) on AWS, entirely from code, and watches it.

| Layer | Tool | What it does |
|---|---|---|
| Infrastructure | **Terraform** (AWS provider 6, community VPC, security-group and EC2 modules) | A VPC with public and private subnets, a NAT gateway, 3 EC2 servers with fixed private IPs and one IAM role each. State lives in S3 |
| Configuration | **Ansible**, run from a controller inside the private subnet | Installs Docker everywhere, runs the app container, node_exporter, Prometheus, Grafana and cloudflared |
| Containers | **Docker**, multi-stage build, **Amazon ECR** | The app is built and pushed by the controller, then pulled and run by the web server |
| Monitoring | **Prometheus + Grafana** in Docker Compose | Scrapes node_exporter on the web server; a dashboard shows CPU, memory and disk |
| Domain and access | **Cloudflare** DNS (proxied, SSL Flexible) and a **Cloudflare Tunnel** | The app is public on port 80 behind Cloudflare. Grafana is reachable only through an outbound tunnel; the monitoring server has no public IP and no open ports |
| Docs and CI | **GitHub Actions + GitHub Pages** | Publishes this README on every push to `main`, and checks Terraform formatting on every pull request |

Secrets never go into git. The SSH key for Ansible, the Grafana admin password and the tunnel token are SecureStrings in **SSM Parameter Store**. Only the controller may read them, and Ansible writes them on the servers at run time with `no_log`.

## Architecture

```
 Visitors ──https──► Cloudflare ◄──outbound tunnel── cloudflared (no inbound port)
                        │  web.ikhwannaufal.my: A record, proxied, SSL Flexible
                        │  http :80
                        ▼
┌─ AWS ap-southeast-1 ─────────────────────────────────────────────────────────┐
│ ┌─ devops-vpc 10.0.0.0/24 ─────────────────────────────────────────────────┐ │
│ │ ┌─ public 10.0.0.0/25 ───────────┐  ┌─ private 10.0.0.128/25 ──────────┐ │ │
│ │ │ web server 10.0.0.5            │  │ Ansible controller 10.0.0.135    │ │ │
│ │ │  + Elastic IP devops-web-eip   │  │  SSH :22 to .5 and .136          │ │ │
│ │ │  ship container :80            │  │  builds + pushes image to ECR    │ │ │
│ │ │  node_exporter :9100           │  │                                  │ │ │
│ │ │                                │  │ monitoring server 10.0.0.136     │ │ │
│ │ │ devops-public-sg               │  │  Prometheus 127.0.0.1:9090       │ │ │
│ │ │ devops-igw · devops-ngw (NAT)  │  │  Grafana    127.0.0.1:3000       │ │ │
│ │ │                                │  │  cloudflared (no ports)          │ │ │
│ │ │                                │  │                                  │ │ │
│ │ │                                │  │ devops-private-sg                │ │ │
│ │ └────────────────────────────────┘  └──────────────────────────────────┘ │ │
│ └──────────────────────────────────────────────────────────────────────────┘ │
│                                                                              │
│  S3: devops-bootcamp-terraform-ikhwannaufal (Terraform state)                │
│  ECR: devops-bootcamp/final-project-ikhwannaufal (app image v1)              │
│  SSM Parameter Store: Ansible SSH key, Grafana password, tunnel token        │
└──────────────────────────────────────────────────────────────────────────────┘
 Prometheus ──scrape :9100──► web server  (only 10.0.0.136 may reach :9100)
 controller ──SSH :22──► web, monitoring  (Ansible over private IPs)
 laptop ──aws ssm start-session──► any server  (no SSH from the internet)
```

**Security groups**

| Group | Port | From | Why |
|---|---|---|---|
| `devops-public-sg` (web) | 80 | `0.0.0.0/0` | The public app |
| | 9100 | `10.0.0.136/32` | Only Prometheus may scrape node_exporter |
| | 22 | `10.0.0.0/24` | Ansible from the controller |
| `devops-private-sg` (controller, monitoring) | 22 | `10.0.0.0/24` | Ansible from the controller |
| | 3000, 9090 | **closed** | Grafana and Prometheus are reached only through the tunnel |

**IAM, one role per server (least privilege)**

| Server | Policies |
|---|---|
| Web | SSM core, ECR read-only (pull) |
| Controller | SSM core, ECR PowerUser (build and push), `ssm:GetParameter` on exactly 3 parameters |
| Monitoring | SSM core only |

## Repository layout

```
devops-bootcamp-project/
├── app/                      # Infratify/ship source + multi-stage Dockerfile
├── terraform/
│   ├── providers.tf          # AWS provider, S3 backend with use_lockfile
│   ├── network.tf            # VPC, subnets, route tables, IGW, NAT
│   ├── security.tf           # devops-public-sg, devops-private-sg
│   ├── ec2.tf                # 3 servers, IAM roles, Elastic IP, SSM read policy
│   ├── userdata-controller.sh# controller bootstrap: Ansible, aws-cli, SSH key, repo clone
│   └── outputs.tf            # web_public_ip, instance_ids
├── ansible/
│   ├── ansible.cfg, inventory.ini      # private IPs only
│   ├── playbook-docker.yaml            # geerlingguy.docker on all hosts
│   ├── playbook-app.yaml               # ECR login + docker compose (compose-web.yaml)
│   ├── playbook-exporter.yaml          # prometheus.prometheus.node_exporter on web
│   ├── playbook-monitoring.yaml        # Prometheus, Grafana, cloudflared (compose-monitoring.yaml)
│   ├── prometheus.yaml                 # scrape config
│   └── dashboard.json                  # Grafana dashboard (CPU, memory, disk)
├── images/                   # screenshots used below
├── _config.yml               # GitHub Pages: publish only this README and images/
└── .github/workflows/
    ├── pages.yaml            # publish this README to GitHub Pages
    └── format.yaml           # terraform fmt -check on every pull request
```

## Prerequisites

| What | Notes |
|---|---|
| AWS account and CLI | Region `ap-southeast-1`, a user that can run Terraform, plus the Session Manager plugin for `aws ssm start-session` |
| Terraform `>= 1.15` | AWS provider `~> 6.0` |
| An EC2 key pair | `ikhwannaufal-key` (ED25519), used by Ansible to reach the web and monitoring servers |
| A Cloudflare zone | `ikhwannaufal.my` (stand-in for `infratify.com`) |

**Created once by hand** (they survive the nightly `terraform destroy`):

```bash
# 1. Terraform state bucket (versioning on)
aws s3api create-bucket --bucket devops-bootcamp-terraform-ikhwannaufal --region ap-southeast-1 \
  --create-bucket-configuration LocationConstraint=ap-southeast-1
aws s3api put-bucket-versioning --bucket devops-bootcamp-terraform-ikhwannaufal \
  --versioning-configuration Status=Enabled

# 2. ECR repository for the app image
aws ecr create-repository --region ap-southeast-1 --repository-name devops-bootcamp/final-project-ikhwannaufal

# 3. Secrets in SSM Parameter Store (SecureString)
aws ssm put-parameter --region ap-southeast-1 --type SecureString \
  --name /devops-final-project/ansible-private-key --value "file://$HOME/.ssh/id_ed25519"
aws ssm put-parameter --region ap-southeast-1 --type SecureString \
  --name /devops-final-project/grafana-admin-password --value "$(openssl rand -hex 16)"
read -rs TUNNEL_TOKEN   # paste the Cloudflare tunnel token; nothing is echoed or saved in history
aws ssm put-parameter --region ap-southeast-1 --type SecureString \
  --name /devops-final-project/tunnel-token --value "$TUNNEL_TOKEN"; unset TUNNEL_TOKEN
```

## Step by step

### 1. Infrastructure with Terraform

```bash
cd terraform
terraform init      # S3 backend: key final-project/terraform.tfstate, use_lockfile = true
terraform plan
terraform apply     # about 42 resources
terraform output    # web_public_ip, instance_ids
```

- `network.tf` uses `terraform-aws-modules/vpc/aws`: `devops-vpc` `10.0.0.0/24` in `ap-southeast-1a`, `devops-public-subnet` `10.0.0.0/25`, `devops-private-subnet` `10.0.0.128/25`, `devops-public-route`, `devops-private-route`, `devops-igw` and one NAT gateway `devops-ngw`.
- `security.tf` uses `terraform-aws-modules/security-group/aws` with exact names (`use_name_prefix = false`). The rules are in the table above.
- `ec2.tf` uses `terraform-aws-modules/ec2-instance/aws` with Ubuntu 24.04 for 3 servers:

| Name | Type | Subnet | Private IP | Extras |
|---|---|---|---|---|
| `devops-web-server` | t3.micro | public | `10.0.0.5` | Elastic IP `devops-web-eip` |
| `devops-ansible-controller` | t3.small | private | `10.0.0.135` | `userdata-controller.sh` |
| `devops-monitoring-server` | t3.small | private | `10.0.0.136` | |

The controller bootstraps itself on first boot (`userdata-controller.sh`). It installs git and Ansible (in a retry loop, because the NAT gateway may not be ready yet), installs aws-cli, fetches the SSH key from SSM into `~/.ssh/id_ed25519`, and clones this repo.

### 2. Configuration with Ansible (run on the controller)

```bash
aws ssm start-session --region ap-southeast-1 --target <controller-id>   # from terraform output
sudo su - ubuntu
cd ~/devops-bootcamp-project/ansible
ansible all -m ping
ansible-galaxy role install geerlingguy.docker
ansible-galaxy collection install prometheus.prometheus
ansible-playbook playbook-docker.yaml
```

`inventory.ini` holds the private IPs only: `[web]` `10.0.0.5`, `[monitoring]` `10.0.0.136`, and `[controller]` (local, because the controller builds the image).

### 3. Build the image and push it to ECR (on the controller)

The `app/Dockerfile` has two stages: `node:20` runs `npm clean-install` and `npm run build`, then `nginx:alpine` serves only `dist/`.

```bash
cd ~/devops-bootcamp-project/app
docker build -t final-project:v1 .
aws ecr get-login-password --region ap-southeast-1 | docker login --username AWS --password-stdin 655503101621.dkr.ecr.ap-southeast-1.amazonaws.com
docker tag final-project:v1 655503101621.dkr.ecr.ap-southeast-1.amazonaws.com/devops-bootcamp/final-project-ikhwannaufal:v1
docker push 655503101621.dkr.ecr.ap-southeast-1.amazonaws.com/devops-bootcamp/final-project-ikhwannaufal:v1
```

### 4. Run the app on the web server

```bash
ansible-playbook playbook-app.yaml
```

The playbook installs aws-cli on the web server, logs in to ECR with the web server's read-only role, copies `compose-web.yaml` to `/opt/ship`, and runs `docker compose up -d`. The result is the `v1` image on port 80 with `restart: unless-stopped`.

### 5. Monitoring

```bash
ansible-playbook playbook-exporter.yaml     # node_exporter on 10.0.0.5:9100
ansible-playbook playbook-monitoring.yaml   # Prometheus, Grafana, cloudflared on 10.0.0.136
```

- `prometheus.yaml` scrapes `localhost:9090` and `10.0.0.5:9100` every 15 seconds.
- `compose-monitoring.yaml` runs Prometheus and Grafana on **`127.0.0.1` only**, which adds a second lock behind the security group. Grafana's admin password comes from `.env`, and Grafana's data lives in the `grafana-data` volume.
- The playbook reads the Grafana password and the tunnel token from SSM on the controller (`delegate_to: localhost`, `no_log: true`). It writes them to `/opt/monitoring/.env` (mode `0600`), and a handler restarts Prometheus when its config changes.
- Grafana setup: add the data source **Prometheus** at `http://prometheus:9090` (the compose service name), then **Import** `ansible/dashboard.json`. The dashboard is "Web Server Overview", with CPU busy %, Memory used % and Disk used % on `/`.

### 6. Domain and secure access (Cloudflare)

- **App:** DNS record `web` → type **A** → the Elastic IP (`terraform output web_public_ip`), **Proxied**. SSL/TLS mode **Flexible**, because Cloudflare reaches the origin over HTTP port 80.
- **Monitoring:** Zero Trust → Networks → Tunnels → create the tunnel **`devops-final-project`** (Cloudflared). Add a route → **Published application**: `monitoring.ikhwannaufal.my` → **HTTP** `grafana:3000`. Cloudflare creates the CNAME. The token goes into SSM (see Prerequisites), and `cloudflared` runs as a compose service with `tunnel --no-autoupdate run --token ...` and **no published ports**. It dials out through the NAT gateway, so no inbound rule exists anywhere.

### 7. Repeatable

Every playbook can run again without changing anything. Tasks that would always report a change use `changed_when` (the ECR login is never a change, and `compose up` only counts as one when a container is `Started`).

### 8. CI/CD with GitHub Actions

| Workflow | Runs on | Does |
|---|---|---|
| `.github/workflows/pages.yaml` | push to `main`, or by hand | `jekyll-build-pages` turns this README into a site; `deploy-pages` publishes it. It needs `pages: write` and `id-token: write`. `_config.yml` keeps `app/`, `terraform/` and `ansible/` out of the site |
| `.github/workflows/format.yaml` | every pull request, and push to `main` | `terraform fmt -check -recursive -diff terraform/`. An unformatted file fails the check on the PR before it can be merged. It only has `contents: read` |

The site is served on my own domain, `docs.ikhwannaufal.my`:

- Cloudflare DNS has a **CNAME** `docs` → `ikhwannaufal.github.io`, set to **DNS only** (grey cloud), so GitHub can verify the name and issue its own HTTPS certificate.
- In GitHub, **Settings → Pages → Custom domain** is `docs.ikhwannaufal.my`, with **Enforce HTTPS** on.
- A workflow-based Pages site needs no `CNAME` file in the repo.

## Evidence

### Infrastructure

**S3 backend.** `terraform/providers.tf` uses bucket `devops-bootcamp-terraform-ikhwannaufal`, key `final-project/terraform.tfstate`, with `use_lockfile = true`. The state object is in the bucket, with versioning enabled:

![Terraform state in S3](images/s3-backend.png)

**VPC resource map**: `devops-vpc` with both subnets, both named route tables, `devops-igw` and `devops-ngw`:

![VPC resource map](images/vpc-resource-map.png)

| Subnets | Route tables |
|---|---|
| ![Subnets](images/subnets.png) | ![Route tables](images/route-tables.png) |

(The extra rows in these lists belong to the default VPC and to an older lesson VPC, not to this project.)

| Internet gateway | NAT gateway |
|---|---|
| ![Internet gateway](images/internet-gateway.png) | ![NAT gateway](images/nat-gateway.png) |

**Security groups.** `devops-public-sg` allows 80 from anywhere, 22 from the VPC, and 9100 only from `10.0.0.136/32`:

![devops-public-sg inbound rules](images/sg-public.png)

`devops-private-sg` allows only 22 from the VPC. There is no rule for 3000 or 9090:

![devops-private-sg inbound rules](images/sg-private.png)

**Three EC2 servers.** `devops-web-server` (t3.micro, with the Elastic IP), plus `devops-monitoring-server` and `devops-ansible-controller` (t3.small, no public IP):

![EC2 instances](images/ec2-instances.png)

### Configuration management

**Ansible controller.** `ansible all -m ping` from the controller, over private IPs:

![ansible all -m ping](images/ansible-ping.png)

**Image in ECR.** `v1` in `devops-bootcamp/final-project-ikhwannaufal`:

![ECR image v1](images/ecr-image-v1.png)

**App as a container.** `ansible web -a "docker ps"` shows `ship-ship-1` Up on `0.0.0.0:80`. Before going public, the image was taste-tested on the controller through an SSM port-forwarding tunnel:

![Taste test on localhost:8080](images/taste-test-localhost.png)

**Repeatable.** The final run of all four playbooks on a fully built stack (PLAY RECAPs):

```
===== playbook-docker.yaml
ansible-controller : ok=13 changed=0 unreachable=0 failed=0 skipped=12
monitoring-server  : ok=13 changed=0 unreachable=0 failed=0 skipped=12
web-server         : ok=13 changed=0 unreachable=0 failed=0 skipped=12
===== playbook-app.yaml
web-server         : ok=6  changed=0 unreachable=0 failed=0 skipped=0
===== playbook-exporter.yaml
web-server         : ok=29 changed=0 unreachable=0 failed=0 skipped=11
===== playbook-monitoring.yaml
monitoring-server  : ok=7  changed=0 unreachable=0 failed=0 skipped=0
```

(With cloudflared added in step 6, `playbook-monitoring.yaml` reports `ok=8 changed=0` on its second run.)

### Monitoring

**Prometheus.** `/targets` shows both targets UP:

![Prometheus targets](images/prometheus-targets.png)

**Grafana dashboard and web server metrics.** CPU, memory and disk for `10.0.0.5`, served at `monitoring.ikhwannaufal.my`:

![Grafana dashboard](images/dashboard-monitoring-domain.png)

### Domain and secure access

**Domain.** The app at `https://web.ikhwannaufal.my`:

![App on the domain](images/app-web-domain.png)

```
$ curl -sI https://web.ikhwannaufal.my
HTTP/2 200
server: cloudflare
```

**Tunnel.** Grafana at `https://monitoring.ikhwannaufal.my` (the dashboard screenshot above). The tunnel `devops-final-project` is Healthy, with the published application `monitoring.ikhwannaufal.my`:

![Cloudflare tunnel healthy](images/tunnel-healthy.png)

cloudflared logs show the outbound connection:

```
INF precheck component="UDP Connectivity" details="QUIC connection successful" status=pass target=region2.v2.argotunnel.com
INF precheck component="Cloudflare API" details="API is reachable" status=pass target=api.cloudflare.com:443
```

**Monitoring is not public:**

```
$ aws ec2 describe-instances --instance-ids <monitoring-id> --query '...[PrivateIpAddress,PublicIpAddress]'
10.0.0.136   None                                   # no public IP at all

$ curl -s --max-time 5 http://10.0.0.136:3000      # from the internet
(timeout, rc=28)
$ curl -s --max-time 5 http://<web-ip>:3000        # timeout
$ curl -s --max-time 5 http://<web-ip>:9090        # timeout

# from the web server, inside the VPC: devops-private-sg only allows 22
web-server | FAILED | rc=28

# control test, on the monitoring server itself: Grafana is alive on 127.0.0.1 only
monitoring-server | CHANGED | rc=0 >> 200
```

## Bonus

| Bonus | Points | How it is done | Evidence |
|---|---|---|---|
| IAM least privilege per server | +2 | One role per server: web can only **pull** from ECR, the controller can **push** and read exactly 3 SSM parameters, monitoring has SSM only | `terraform/ec2.tf`, and the [IAM table](#architecture) above |
| Code format checked in CI/CD | +2 | `.github/workflows/format.yaml` runs `terraform fmt -check` on every pull request and on `main` | The green **Check code format** runs in the [Actions tab](https://github.com/ikhwannaufal/devops-bootcamp-project/actions) |
| Pages on my own domain | +2 | CNAME `docs.ikhwannaufal.my` → GitHub Pages, with HTTPS enforced | [https://docs.ikhwannaufal.my](https://docs.ikhwannaufal.my) |

## Daily routine

The stack is destroyed every evening (`terraform destroy`) and rebuilt each morning:

1. `terraform apply` and wait about 5 minutes for the controller bootstrap (`tail /var/log/cloud-init-output.log` should end with `finished at`).
2. On the controller: `ansible-galaxy role install geerlingguy.docker`, `ansible-galaxy collection install prometheus.prometheus`, then `playbook-docker`, `playbook-app`, `playbook-exporter` and `playbook-monitoring`.
3. In Cloudflare, update the `web` A record to the new Elastic IP.
4. At `https://monitoring.ikhwannaufal.my`, add the Prometheus data source and import `dashboard.json`.

What survives the destroy: the S3 state bucket, the ECR image, the SSM parameters, the Cloudflare tunnel and its CNAME.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| The controller has no Ansible after a fresh apply; the log shows `W:` warnings from apt | The NAT gateway wasn't ready when the controller booted | `userdata-controller.sh` retries `apt-get update && install` in an `until` loop |
| A playbook fails with `503 Service Unavailable` from the Ubuntu mirror | A temporary mirror problem | Run the playbook again; it is idempotent |
| `docker ps` says permission denied right after the Docker playbook | Group membership only applies to new sessions | Log out and back in (`exit`, then `sudo su - ubuntu`) |
| `ansible ... -a "docker ps --format ..."` with a Go template gives a template error | Ansible treats double curly braces as its own Jinja blanks | Use a plain `docker ps` |
| `ansible-galaxy collection list prometheus.prometheus` prints nothing | The apt Ansible package doesn't include that collection | `ansible-galaxy collection install prometheus.prometheus` (needed after every rebuild) |
| `localhost:9090` refused in the browser | The SSM port-forwarding session isn't running | Start `AWS-StartPortForwardingSession` first, and wait for "Waiting for connections" |
| Grafana says "datasource not found" after an import | The dashboard was exported with a data-source ID from an old Grafana | Export "for another instance" (as `dashboard.json` is), or pick the data source when importing |
| Grafana can't reach `localhost:9090` | Inside a container, `localhost` is the container itself | Use the compose service name: `http://prometheus:9090` |
| `https://monitoring...` returns error 530 | The tunnel has no running connector | Check `docker logs monitoring-cloudflared-1`; the tunnel should show Healthy |
| `https://web...` doesn't load after a rebuild | The Elastic IP changed | Update the `web` A record to `terraform output web_public_ip` |
| The Cloudflare dashboard is "temporarily unavailable" after MFA | A stale login cookie | Try an incognito window |
| "Enforce HTTPS" is greyed out after adding the custom domain | GitHub's certificate isn't issued yet, or the `docs` record is proxied (orange cloud) | Set the record to DNS only and wait up to about 15 minutes |
| The Pages deploy fails with a `GITHUB_TOKEN` permission error | The workflow lacks `pages: write` | `permissions:` with `pages: write` and `id-token: write` (see `.github/workflows/pages.yaml`) |
