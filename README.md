# KIE Four Eyes Workflow - AWS ECS/Fargate Deployment Guide

This repository contains a complete Four Eyes approval workflow application with infrastructure-as-code for deploying to AWS ECS/Fargate with integrated Keycloak authentication.

---

## Table of Contents

1. [Architecture Overview](#architecture-overview)
2. [Why We Build These Images](#why-we-build-these-images)
3. [ECS Deployment Components](#ecs-deployment-components)
4. [Prerequisites](#prerequisites)
5. [Configuration Reference](#configuration-reference)
6. [URL and Endpoint Reference](#url-and-endpoint-reference)
7. [Script Reference](#script-reference)
8. [Deployment Steps](#deployment-steps)
9. [Troubleshooting](#troubleshooting)
10. [Service Management](#service-management)
11. [Lab Instructions](#lab-instructions-four-eyes-principle)

---

## Architecture Overview

```
                         Internet
                            │
            ┌───────────────┼───────────────┐
            │               │               │
            ▼               ▼               ▼
    ┌───────────────┐ ┌───────────────┐ ┌───────────────┐
    │   KIE ALB     │ │ Keycloak ALB  │ │  Console ALB  │
    │ kie.domain    │ │ kc.domain     │ │ console.domain│
    │   (HTTPS)     │ │   (HTTPS)     │ │   (HTTPS)     │
    └───────┬───────┘ └───────┬───────┘ └───────┬───────┘
            │                 │                 │
            ▼                 ▼                 ▼
    ┌─────────────────────────────────────────────────────┐
    │                  ECS Fargate Cluster                 │
    │  ┌─────────────┐ ┌─────────────┐ ┌─────────────┐   │
    │  │  KIE App    │ │  Keycloak   │ │  Management │   │
    │  │  Service    │ │  Service    │ │  Console    │   │
    │  │  (Port 8080)│ │  (Port 8080)│ │  (Port 8080)│   │
    │  └──────┬──────┘ └──────┬──────┘ └─────────────┘   │
    │         │               │                           │
    │         └───────┬───────┘                           │
    │                 ▼                                   │
    │         ┌─────────────┐                             │
    │         │    RDS      │                             │
    │         │ PostgreSQL  │                             │
    │         │ (kogito DB) │                             │
    │         │ (keycloak)  │                             │
    │         └─────────────┘                             │
    └─────────────────────────────────────────────────────┘
```

**Components:**
| Component | Purpose |
|-----------|---------|
| **KIE App** | Main workflow application (Four Eyes approval process) |
| **Keycloak** | OIDC identity provider for authentication |
| **Management Console** | Web UI for monitoring and managing process instances |
| **RDS PostgreSQL** | Shared database for KIE app persistence and Keycloak |

---

## Why We Build These Images

### 1. KIE Application Image

**What it contains:**
- Quarkus-based KIE runtime with your BPMN workflows
- Embedded Data Index for GraphQL queries
- Embedded Jobs Service for timer handling
- PostgreSQL JDBC driver for persistence

**Why we build it:**
- Packages your custom BPMN processes and Java services
- Compiles the application in production mode (`-Pprod`)
- Creates a `linux/amd64` image required by AWS Fargate

**Build process:**
```bash
# 1. Build the Quarkus application with production profile
./mvnw clean package -Pprod -DskipTests

# 2. Build Docker image for Fargate (MUST be linux/amd64)
docker buildx build --platform linux/amd64 -t kie-app:latest .

# 3. Push to ECR
docker push ${ECR_REPO}:latest
```

### 2. Keycloak Image

**What it contains:**
- Keycloak 26.0.5 with PostgreSQL support
- Pre-configured `kie` realm with users and clients
- Optimized production build

**Why we build it:**
- Embeds the `kie-realm.json` with pre-configured:
  - **Clients**: `kie-app` (confidential), `kie-management-console` (public)
  - **Users**: admin, jdoe, alex, alice with appropriate roles
  - **Audience mapper**: Required for Management Console → KIE App authentication
- Configures hostname settings for HTTPS/ALB termination

**Key Dockerfile settings explained:**
```dockerfile
# Build optimized Keycloak with PostgreSQL support (BUILD-TIME options)
RUN /opt/keycloak/bin/kc.sh build --db=postgres --health-enabled=true

# Runtime configuration for ALB/HTTPS termination
CMD ["start", "--optimized", "--import-realm", \
     "--spi-import-importer-dir-strategy=OVERWRITE_EXISTING", \  # Re-import realm on restart
     "--proxy-headers=xforwarded", \       # Trust X-Forwarded-* headers from ALB
     "--hostname=https://keycloak.domain", \  # External HTTPS URL users see
     "--hostname-admin=https://keycloak.domain", \  # Admin console URL
     "--hostname-backchannel-dynamic=true", \  # Allow internal HTTP communication
     "--http-enabled=true"]                # Accept HTTP from ALB (SSL terminates at ALB)
```

### 3. Database (RDS PostgreSQL)

**What it stores:**
- `kogito` database: Process instances, user tasks, jobs, data index
- `keycloak` database: Users, realms, clients, sessions

**Why RDS:**
- Managed service with automatic backups
- Shared between KIE and Keycloak (cost savings)
- Persistent storage across container restarts

---

## ECS Deployment Components

### What Terraform Creates and Why

| Resource | Purpose |
|----------|---------|
| **VPC** | Isolated network for all resources |
| **Public Subnets** | For ALBs (internet-facing) |
| **Private Subnets** | For ECS tasks and RDS (no direct internet access) |
| **NAT Gateway** | Allows private subnet resources to reach internet (ECR, etc.) |
| **3 ALBs** | Separate load balancers for KIE, Keycloak, and Console |
| **ECS Cluster** | Container orchestration with Fargate |
| **ECR Repositories** | Docker image storage for KIE app and Keycloak |
| **RDS PostgreSQL** | Managed database |
| **Security Groups** | Network access control |
| **IAM Roles** | Permissions for ECS tasks |
| **CloudWatch Log Groups** | Centralized logging |
| **Cloud Map** | Internal service discovery (`keycloak.local`) |

### ECS Services Configuration

Each service is configured with:
- **Fargate Spot** for 70% cost savings
- **Health checks** on `/q/health/ready` or `/health/ready`
- **Auto-restart** on failure
- **CloudWatch logging**

---

## Prerequisites

Before deploying this infrastructure, you need:

### 1. AWS Account and CLI
- AWS account with appropriate permissions (EC2, RDS, ECS, ALB, Route53, ACM)
- AWS CLI configured: `aws configure`
- Terraform installed (version >= 1.0)

### 2. Domain and SSL Certificates
This deployment uses HTTPS with AWS Certificate Manager (ACM). You need ACM certificates for your domains:

```bash
# Example: Request certificates via ACM (must validate via DNS or email)
aws acm request-certificate \
  --domain-name kie.example.com \
  --validation-method DNS \
  --region us-east-1

aws acm request-certificate \
  --domain-name keycloak.example.com \
  --validation-method DNS \
  --region us-east-1

aws acm request-certificate \
  --domain-name console.example.com \
  --validation-method DNS \
  --region us-east-1
```

**Note:** The Terraform configuration expects ACM certificates to already exist and be validated. Update the certificate domain names in `terraform/main.tf` (lines 17-29) to match your domains.

### 3. Route53 Hosted Zone
- A Route53 hosted zone for your domain
- DNS records will be created automatically or can be added manually after deployment

---

## Configuration Reference

> **⚠️ Important Note on Instance Sizing**
>
> The instance sizes configured in this repository (e.g., `db.t4g.micro`, `512` CPU, `1024` memory) are intended **solely for proof-of-concept and capability demonstration purposes**. These configurations are **not recommended for production workloads**. Before deploying to production, you should evaluate and adjust instance sizes based on your specific performance requirements, expected load, and scalability needs.

### Terraform Variables (`terraform/terraform.tfvars`)

```hcl
# =============================================================================
# AWS Configuration
# =============================================================================
aws_region   = "us-east-1"
project_name = "kogito-foureyes"    # Prefix for all AWS resources

# =============================================================================
# Database Configuration (RDS PostgreSQL)
# =============================================================================
db_name           = "kogito"
db_username       = "kie"
db_password       = "ChangeThisPasswordInProduction!"  # CHANGE THIS!
db_instance_class = "db.t4g.micro"                     # Smallest instance (~$15/mo)

# =============================================================================
# Keycloak Configuration
# =============================================================================
deploy_keycloak         = true          # Set false to use external IdP
keycloak_admin_password = "Admin2024!"  # Keycloak admin console password
keycloak_task_cpu       = "512"         # 0.5 vCPU
keycloak_task_memory    = "1024"        # 1 GB RAM

# =============================================================================
# KIE Application Configuration
# =============================================================================
task_cpu    = "512"                     # 0.5 vCPU
task_memory = "1024"                    # 1 GB RAM

# =============================================================================
# OIDC Configuration
# =============================================================================
oidc_secret       = "secret"            # Must match kie-realm.json client secret
external_oidc_url = ""                  # Only used when deploy_keycloak = false
```

### Application Properties (`src/main/resources/application-prod.properties`)

#### Database/Persistence Settings
```properties
# Enable KIE's Flyway for automatic database migrations
kie.flyway.enabled=true
kogito.persistence.type=jdbc

# PostgreSQL connection (values injected via ECS environment variables)
quarkus.datasource.db-kind=postgresql
quarkus.datasource.username=${DB_USERNAME:kie}
quarkus.datasource.password=${DB_PASSWORD:changeme}
quarkus.datasource.jdbc.url=${DB_URL:jdbc:postgresql://localhost:5432/kogito}
```

#### OIDC/Keycloak Settings
```properties
# Enable OIDC authentication
quarkus.oidc.enabled=true
quarkus.oidc.auth-server-url=${OIDC_AUTH_SERVER_URL}  # e.g., https://keycloak.domain/realms/kie
quarkus.oidc.client-id=kie-app                        # Must match Keycloak client
quarkus.oidc.credentials.secret=${OIDC_SECRET:secret} # Client secret
quarkus.oidc.application-type=service                 # Backend service type
quarkus.oidc.tls.verification=none                    # Skip cert verification (ALB handles SSL)

# Wait for Keycloak to be ready on startup
quarkus.oidc.connection-delay=30s
quarkus.oidc.connection-retry-count=5
```

#### Authentication Policies (What Requires Auth)
```properties
# Require authentication for all paths by default
quarkus.http.auth.permission.authenticated.paths=/*
quarkus.http.auth.permission.authenticated.policy=authenticated

# Public endpoints (no auth required)
# - /q/* : Health checks, metrics, Swagger UI, GraphQL UI
# - /graphql : GraphQL API (Management Console uses this with JWT token)
quarkus.http.auth.permission.public.paths=/q/*,/docs/*,/oidc/info,/graphql,/graphql/*
quarkus.http.auth.permission.public.policy=permit
```

**Why `/graphql` is public:** The Management Console queries `/graphql` with its own JWT token. The endpoint must be accessible, but data is protected by token validation.

#### Service URL Routing
```properties
# SERVICE_URL is the external HTTPS URL of the KIE app
kogito.service.url=${SERVICE_URL}           # e.g., https://kie.domain
kogito.jobs-service.url=${SERVICE_URL}      # Jobs service is embedded
kogito.data-index.url=${SERVICE_URL}        # Data index is embedded
```

### Keycloak Realm Configuration (`keycloak/kie-realm.json`)

#### Clients

| Client ID | Type | Purpose |
|-----------|------|---------|
| `kie-app` | Confidential | Backend KIE application authentication |
| `kie-management-console` | Public | Browser-based Management Console |
| `admin-cli` | Public | CLI/API administration |

#### The Audience Mapper (Critical for Management Console!)

The `kie-management-console` client **must** have an audience mapper to include `kie-app` in the token. Without this, KIE app rejects tokens from Management Console.

```json
{
  "clientId": "kie-management-console",
  "publicClient": true,
  "protocolMappers": [
    {
      "name": "kie-app-audience",
      "protocol": "openid-connect",
      "protocolMapper": "oidc-audience-mapper",
      "config": {
        "included.client.audience": "kie-app",
        "id.token.claim": "true",
        "access.token.claim": "true"
      }
    }
  ]
}
```

### Management Console Environment Variables

```hcl
# In terraform/main.tf - Management Console task definition
environment = [
  {
    name  = "RUNTIME_TOOLS_MANAGEMENT_CONSOLE_KOGITO_ENV_MODE"
    value = "PROD"
  },
  {
    name  = "RUNTIME_TOOLS_MANAGEMENT_CONSOLE_DATA_INDEX_ENDPOINT"
    value = "https://kie.domain/graphql"  # KIE app's GraphQL endpoint
  },
  {
    name  = "KOGITO_CONSOLES_KEYCLOAK_URL"
    value = "https://keycloak.domain"     # Keycloak base URL (no /realms/kie)
  },
  {
    name  = "KOGITO_CONSOLES_KEYCLOAK_REALM"
    value = "kie"
  },
  {
    name  = "KOGITO_CONSOLES_KEYCLOAK_CLIENT_ID"
    value = "kie-management-console"
  },
  {
    # This overrides the default "management-console-dev-webapp" client ID
    name  = "RUNTIME_TOOLS_MANAGEMENT_CONSOLE_OIDC_CLIENT_CLIENT_ID"
    value = "kie-management-console"
  }
]
```

---

## URL and Endpoint Reference

### Service URLs

| Service | URL Pattern | Description |
|---------|-------------|-------------|
| KIE Application | `https://<kie-domain>` | Main workflow API |
| Keycloak | `https://<keycloak-domain>` | Identity provider |
| Management Console | `https://<console-domain>` | Process monitoring UI |

### KIE Application Endpoints

| Endpoint | URL | Auth | Description |
|----------|-----|------|-------------|
| Swagger UI | `https://kie.domain/q/swagger-ui` | No | API documentation |
| GraphQL UI | `https://kie.domain/q/graphql-ui` | No | GraphQL playground |
| GraphQL API | `https://kie.domain/graphql` | Token | Data queries |
| Health Check | `https://kie.domain/q/health` | No | Service health |
| Process API | `https://kie.domain/travel` | Yes | Start/manage processes |

### Keycloak Endpoints

| Endpoint | URL | Description |
|----------|-----|-------------|
| Admin Console | `https://keycloak.domain/admin` | Manage users/clients |
| OIDC Discovery | `https://keycloak.domain/realms/kie/.well-known/openid-configuration` | OIDC metadata |
| Token Endpoint | `https://keycloak.domain/realms/kie/protocol/openid-connect/token` | Get tokens |

### Management Console Connection Flow

1. **User opens** `https://console.domain`
2. **Redirects to Keycloak** for login (`kie-management-console` client)
3. **Gets JWT token** with `kie-app` in audience claim
4. **Queries** `https://kie.domain/graphql` with token in `Authorization` header
5. **KIE app validates** token audience and returns data

---

## Script Reference

### `scripts/deploy.sh` - Full Deployment

Runs complete deployment:
1. Initializes Terraform
2. Creates AWS infrastructure
3. Builds and pushes Keycloak image
4. Builds and pushes KIE app image
5. Forces ECS service redeployment

### `scripts/build-and-push.sh` - Build KIE App

```bash
# What it does:
1. Gets ECR URL from Terraform outputs
2. Logs into ECR
3. Builds Quarkus app (mvn package -Pprod)
4. Builds Docker image (--platform linux/amd64)
5. Tags with :latest and git SHA
6. Pushes to ECR
```

### `scripts/build-and-push-keycloak.sh` - Build Keycloak

```bash
# What it does:
1. Checks if deploy_keycloak = true
2. Gets Keycloak ECR URL
3. Builds custom image with kie-realm.json
4. Pushes to ECR
```

### `scripts/start-process.sh` - Quick Test

```bash
./scripts/start-process.sh              # Start process as jdoe
./scripts/start-process.sh alex password  # Start as different user
```

### `scripts/test-process.sh` - Full Workflow Test

Runs complete four-eyes approval:
1. Authenticates as jdoe
2. Creates travel request
3. Completes first approval
4. Authenticates as alex
5. Completes second approval

### `scripts/cleanup.sh` - Destroy Everything

```bash
./scripts/cleanup.sh
# Type 'yes' to confirm
# Deletes ALL AWS resources including database
```

---

## Deployment Steps

### Prerequisites

```bash
# Install tools (macOS)
brew install awscli terraform jq maven

# Configure AWS
aws configure
aws sts get-caller-identity  # Verify access
```

### Step 1: Configure

```bash
# Copy example config
cp terraform/terraform.tfvars.example terraform/terraform.tfvars

# Edit with your values (MUST change db_password)
vi terraform/terraform.tfvars
```

### Step 2: Deploy Infrastructure

```bash
cd terraform
terraform init
terraform plan
terraform apply  # Type 'yes'
```

### Step 3: Build and Push Images

```bash
# Build and push KIE app
./scripts/build-and-push.sh

# Build and push Keycloak
./scripts/build-and-push-keycloak.sh
```

### Step 4: Deploy Services

```bash
# Force ECS to pull new images
aws ecs update-service --cluster kogito-foureyes-cluster \
  --service kogito-foureyes-keycloak-service --force-new-deployment --region us-east-1

aws ecs update-service --cluster kogito-foureyes-cluster \
  --service kogito-foureyes-service --force-new-deployment --region us-east-1

aws ecs update-service --cluster kogito-foureyes-cluster \
  --service kogito-foureyes-management-console-service --force-new-deployment --region us-east-1
```

### Step 5: Verify

```bash
# Wait 3-5 minutes, then check
cd terraform && terraform output

# Test the workflow
./scripts/start-process.sh
```

---

## Troubleshooting

### Keycloak Admin Console Shows 404 for Static Resources

**Symptom:** Admin console loads but CSS/JS return 404

**Cause:** Incorrect hostname configuration for Keycloak 26

**Solution:** Verify Dockerfile has:
```dockerfile
CMD ["start", "--optimized", "--import-realm", \
     "--hostname=https://keycloak.domain", \
     "--hostname-admin=https://keycloak.domain", ...]
```

### Management Console "Client ID not found"

**Symptom:** Error connecting to runtime in Management Console

**Cause:** Default client ID `management-console-dev-webapp` instead of `kie-management-console`

**Solution:** Set environment variable:
```
RUNTIME_TOOLS_MANAGEMENT_CONSOLE_OIDC_CLIENT_CLIENT_ID=kie-management-console
```

### "Failed to get token from identity provider"

**Symptom:** Management Console can't authenticate

**Cause:** Missing audience mapper or client misconfiguration

**Solution:**
1. Verify `kie-management-console` is a public client
2. Add audience mapper for `kie-app` (see Configuration Reference)

### KIE App Can't Connect to Keycloak

**Symptom:** OIDC connection errors in logs

**Cause:** KIE starting before Keycloak is ready

**Solution:** Already configured in application-prod.properties:
```properties
quarkus.oidc.connection-delay=30s
quarkus.oidc.connection-retry-count=5
```

### SSL Certificate Name Mismatch (ERR_CERT_COMMON_NAME_INVALID)

**Symptom:** Browser shows certificate error or wrong domain in certificate

**Cause:** DNS cache pointing to old ALB, receiving wrong certificate

**Solution:**
```bash
# Clear DNS cache (macOS)
sudo dscacheutil -flushcache
sudo killall -HUP mDNSResponder

# Clear DNS cache (Linux)
sudo systemd-resolve --flush-caches

# Or add temporary /etc/hosts entries:
sudo nano /etc/hosts
# Add (get IPs from ALB DNS names):
54.157.243.69 kie.aletyx.dev
3.213.206.166 keycloak.aletyx.dev
18.204.36.49 console.aletyx.dev
```

### DNS Not Resolving After Deployment

**Symptom:** DNS_PROBE_FINISHED_NXDOMAIN or connection timeout

**Cause:** DNS records not updated or not propagated

**Solution:**
```bash
# Get current ALB DNS names
cd terraform
terraform output -json | jq -r '{kie: .kie_app_alb_dns.value, kc: .keycloak_alb_dns.value, mc: .management_console_alb_dns.value}'

# Verify Route53 records point to correct ALBs
aws route53 list-resource-record-sets --hosted-zone-id YOUR_ZONE_ID \
  --query 'ResourceRecordSets[?Type==`A`]'

# Wait 5-60 minutes for DNS propagation
# Or use /etc/hosts as temporary workaround
```

### HTTP 401 Unauthorized on Application Access

**Symptom:** Plain "HTTP ERROR 401" page instead of Keycloak login redirect

**Cause:** OIDC authentication flow not triggering properly

**Solution:**
1. Access Management Console first: https://console.aletyx.dev/
2. This should redirect to Keycloak login
3. After logging in, try accessing main app again
4. Verify KIE app logs show successful OIDC connection

### ECS Tasks Keep Restarting

**Symptom:** Tasks cycling PENDING → RUNNING → STOPPED

**Cause:** Usually health check failures

**Solution:**
1. Check CloudWatch logs: `aws logs tail /ecs/kogito-foureyes --region us-east-1`
2. Verify database connectivity
3. Ensure health check path returns 200

---

## Test Users

| Username | Password | Roles | Can Approve |
|----------|----------|-------|-------------|
| admin | admin | admin, managers, HR, IT | Yes |
| jdoe | password | managers, HR, IT | Yes |
| alex | password | managers, HR, IT | Yes |
| alice | password | HR | No (not in managers) |

---

## Service Management

### Stop Services

```bash
# Stop all ECS services (keeps infrastructure)
for svc in kogito-foureyes-keycloak-service kogito-foureyes-service kogito-foureyes-management-console-service; do
  aws ecs update-service --cluster kogito-foureyes-cluster --service $svc --desired-count 0 --region us-east-1
done

# Stop RDS (note: RDS auto-restarts after 7 days if stopped)
aws rds stop-db-instance --db-instance-identifier kogito-foureyes-db --region us-east-1

# To fully remove all resources:
terraform destroy
```

### Restart Services

```bash
# Start RDS first (wait for it to become available)
aws rds start-db-instance --db-instance-identifier kogito-foureyes-db --region us-east-1

# Then start ECS services
for svc in kogito-foureyes-keycloak-service kogito-foureyes-service kogito-foureyes-management-console-service; do
  aws ecs update-service --cluster kogito-foureyes-cluster --service $svc --desired-count 1 --region us-east-1
done
```

---

## Lab Instructions: Four Eyes Principle

### Overview

The four-eyes principle requires two independent people to approve a decision. This lab implements a travel approval workflow where:
1. First manager reviews and approves
2. Second manager (different person) reviews and approves
3. If either takes too long, escalation occurs

### Process Variables

| Name | Data Type | Tags |
|------|-----------|------|
| firstApprover | String | output |
| secondApprover | String | output |
| request | TravelRequest | input |
| firstApproved | String | output |
| secondApproved | String | output |

### Process Flow

1. **Start Event** → Initiates process
2. **User Task: Approval 1** (Group: managers)
   - Input: request, approved
   - Output: ActorId → firstApprover, approved → firstApproved
3. **User Task: Approval 2** (Group: managers, ExcludedOwnerId: firstApprover)
   - Excludes first approver (four-eyes principle)
   - Output: ActorId → secondApprover, approved → secondApproved
4. **Timer Boundaries** on both tasks for escalation
5. **End Events**

### Test the Process

```bash
# Start a process
./scripts/start-process.sh

# View in Management Console
open https://console.domain

# Or run full automated test
./scripts/test-process.sh
```

---

## Project Structure

```
.
├── .env.example                # Environment variable template
├── keycloak/
│   ├── Dockerfile              # Custom Keycloak image
│   └── kie-realm.json          # Pre-configured realm with users/clients
├── scripts/
│   ├── deploy.sh               # Full deployment
│   ├── build-and-push.sh       # Build KIE app
│   ├── build-and-push-keycloak.sh  # Build Keycloak
│   ├── start-process.sh        # Quick process test
│   ├── test-process.sh         # Full workflow test
│   └── cleanup.sh              # Destroy resources
├── src/
│   └── main/resources/
│       ├── application.properties      # Dev config
│       └── application-prod.properties # Production config
└── terraform/
    ├── main.tf                 # AWS infrastructure
    ├── variables.tf            # Input variables
    ├── outputs.tf              # Output values
    └── terraform.tfvars.example # Example configuration
```
