# Deployment Guide: KIE Four Eyes on AWS ECS/Fargate

This guide provides step-by-step instructions for deploying the KIE Four Eyes approval workflow to AWS ECS/Fargate with integrated Keycloak authentication.

## Table of Contents

1. [Prerequisites](#prerequisites)
2. [Architecture Overview](#architecture-overview)
3. [Deployment Options](#deployment-options)
4. [Step-by-Step Deployment](#step-by-step-deployment)
5. [Verification](#verification)
6. [Testing the Workflow](#testing-the-workflow)
7. [Monitoring & Troubleshooting](#monitoring--troubleshooting)
8. [Updating the Application](#updating-the-application)
9. [Cleanup](#cleanup)
10. [Cost Estimation](#cost-estimation)

---

## Prerequisites

### Required Tools

Install the following tools before proceeding:

| Tool | Minimum Version | Installation (macOS) | Verification |
|------|-----------------|---------------------|--------------|
| AWS CLI | v2.0+ | `brew install awscli` | `aws --version` |
| Terraform | v1.0+ | `brew install terraform` | `terraform --version` |
| Docker | Latest with buildx | [Docker Desktop](https://www.docker.com/products/docker-desktop) | `docker buildx version` |
| jq | Any | `brew install jq` | `jq --version` |
| curl | Any | Pre-installed on macOS | `curl --version` |
| Git | Any | `brew install git` | `git --version` |

### AWS Account Requirements

1. **AWS Account**: An active AWS account with billing enabled
2. **IAM Permissions**: User/role with permissions for:
   - ECS (clusters, services, task definitions)
   - ECR (repositories, push/pull images)
   - RDS (PostgreSQL instances)
   - VPC (networking, subnets, security groups)
   - ALB (load balancers, target groups)
   - CloudWatch (logs, metrics)
   - IAM (roles, policies)

3. **AWS CLI Configuration**:
   ```bash
   aws configure
   # Enter your Access Key ID, Secret Access Key, and default region
   ```

4. **Verify AWS Access**:
   ```bash
   aws sts get-caller-identity
   ```

### Docker Requirements

Ensure Docker Desktop is running and buildx is available:
```bash
docker buildx version
# If not available, enable it in Docker Desktop settings
```

---

## Architecture Overview

```
                         ┌──────────────────────────────────────────────────────┐
                         │                     AWS Cloud                         │
                         │                                                        │
                         │  ┌────────────────────────────────────────────────┐   │
┌──────────────┐         │  │               Application Load Balancer         │   │
│              │         │  │                    (Port 80)                     │   │
│    Client    │─────────│──│  ┌─────────────────┬──────────────────────────┐│   │
│   Browser    │         │  │  │   /realms/*     │    /* (default)          ││   │
│              │         │  │  │   /admin/*      │                          ││   │
└──────────────┘         │  │  │   /resources/*  │                          ││   │
                         │  │  │   /js/*         │                          ││   │
                         │  │  └────────┬────────┴─────────────┬────────────┘│   │
                         │  └───────────│──────────────────────│─────────────┘   │
                         │              │                      │                  │
                         │              ▼                      ▼                  │
                         │  ┌───────────────────┐  ┌───────────────────────────┐ │
                         │  │   ECS Fargate     │  │      ECS Fargate          │ │
                         │  │   ┌───────────┐   │  │   ┌─────────────────┐     │ │
                         │  │   │ Keycloak  │   │  │   │  KIE Four Eyes  │     │ │
                         │  │   │  26.0.5   │   │  │   │   Application   │     │ │
                         │  │   └─────┬─────┘   │  │   └────────┬────────┘     │ │
                         │  │         │         │  │            │              │ │
                         │  └─────────│─────────┘  └────────────│──────────────┘ │
                         │            │                         │                │
                         │            │     ┌───────────────────┘                │
                         │            │     │                                    │
                         │            ▼     ▼                                    │
                         │  ┌────────────────────────────────────────────────┐   │
                         │  │              RDS PostgreSQL 16.6               │   │
                         │  │         (keycloak + kogito databases)          │   │
                         │  └────────────────────────────────────────────────┘   │
                         │                                                        │
                         └────────────────────────────────────────────────────────┘
```

### Components

| Component | Description | AWS Service |
|-----------|-------------|-------------|
| Application Load Balancer | Routes traffic to services | ALB |
| Keycloak | OIDC identity provider (optional) | ECS Fargate |
| KIE Application | Four Eyes approval workflow | ECS Fargate |
| PostgreSQL | Database for both services | RDS |
| Container Registry | Docker image storage | ECR |
| Logs | Application logging | CloudWatch |

---

## Deployment Options

### Option A: Full Deployment (Recommended)

Deploys everything including Keycloak with pre-configured users and realm:
- Keycloak identity provider
- KIE Four Eyes application
- PostgreSQL database
- All networking and security

**Use this option if:**
- You don't have an existing identity provider
- You want a quick, self-contained deployment
- You're running this as a lab/demo

### Option B: External Identity Provider

Deploys only the KIE application, using your existing OIDC provider:
- KIE Four Eyes application
- PostgreSQL database
- All networking and security

**Use this option if:**
- You have an existing Keycloak, Okta, Auth0, or other OIDC provider
- You want to integrate with your organization's SSO
- You need specific identity management features

---

## Step-by-Step Deployment

### Step 1: Clone and Navigate to Project

```bash
cd /path/to/kie-10.1.0-fargate-and-security
```

### Step 2: Create Configuration File

Copy the example configuration:
```bash
cp terraform/terraform.tfvars.example terraform/terraform.tfvars
```

### Step 3: Configure Variables

Edit `terraform/terraform.tfvars` with your preferred editor:

```hcl
# AWS Configuration
aws_region   = "us-east-1"        # Change to your preferred region
project_name = "kogito-foureyes"  # Resource naming prefix

# Database Configuration - CHANGE THESE!
db_name     = "kogito"
db_username = "kie"
db_password = "YourSecurePassword123!"  # Use a strong password!

# Instance sizes (defaults are cost-optimized for labs)
db_instance_class = "db.t4g.micro"      # Smallest RDS instance
task_cpu          = "512"                # 0.5 vCPU
task_memory       = "1024"               # 1 GB RAM

# Scaling
desired_count = 1    # Initial number of tasks
min_capacity  = 1    # Minimum tasks
max_capacity  = 4    # Maximum tasks

# ============================================================================
# KEYCLOAK CONFIGURATION
# ============================================================================

# Option A: Deploy Keycloak (recommended for labs)
deploy_keycloak         = true
keycloak_admin_password = "admin"   # Change for production!
keycloak_task_cpu       = "512"
keycloak_task_memory    = "1024"
oidc_secret             = "secret"  # Pre-configured in realm

# Option B: Use External IdP (uncomment and configure)
# deploy_keycloak   = false
# external_oidc_url = "https://your-keycloak.example.com/realms/your-realm"
# oidc_secret       = "your-client-secret"
```

### Step 4: Deploy Infrastructure

Run the deployment script:
```bash
./scripts/deploy.sh
```

The script will:
1. **Initialize Terraform** - Download required providers
2. **Plan changes** - Show what will be created
3. **Ask for confirmation** - Type `yes` to proceed
4. **Create AWS resources** - Takes approximately 10-15 minutes
5. **Build Docker images** - Build Keycloak and KIE app
6. **Push to ECR** - Upload images to AWS
7. **Deploy services** - Start ECS tasks

**Expected output at the end:**
```
================================================
Deployment initiated successfully!
================================================

Application URLs:
  Main Application: http://kogito-foureyes-alb-xxxxx.us-east-1.elb.amazonaws.com/
  Swagger UI:       http://kogito-foureyes-alb-xxxxx.us-east-1.elb.amazonaws.com/q/swagger-ui
  GraphQL UI:       http://kogito-foureyes-alb-xxxxx.us-east-1.elb.amazonaws.com/q/graphql-ui
  Health Check:     http://kogito-foureyes-alb-xxxxx.us-east-1.elb.amazonaws.com/q/health/live

Keycloak URLs:
  Admin Console:    http://kogito-foureyes-alb-xxxxx.us-east-1.elb.amazonaws.com/admin
  OIDC Realm URL:   http://kogito-foureyes-alb-xxxxx.us-east-1.elb.amazonaws.com/realms/kie

Test Users:
  jdoe / password  (roles: managers, IT, HR)
  alex / password  (roles: managers, IT, HR)
```

### Step 5: Wait for Services to Become Healthy

Services take 3-5 minutes to start after deployment. Check status:
```bash
cd terraform
terraform output
```

---

## Verification

### Check Keycloak Health

```bash
./scripts/check-keycloak.sh
```

Expected output:
```
================================================
Keycloak Health Check
================================================

Keycloak Realm URL: http://xxx.elb.amazonaws.com/realms/kie

Checking OIDC discovery endpoint...
  OIDC Discovery: OK (HTTP 200)

Checking realm endpoint...
  Realm 'kie': OK (HTTP 200)

================================================
Keycloak is healthy!
================================================
```

### Check Application Health

```bash
# Get ALB URL
ALB_URL=$(cd terraform && terraform output -raw alb_url)

# Check health endpoint
curl "${ALB_URL}q/health/live"
```

Expected response:
```json
{"status":"UP","checks":[]}
```

### View ECS Services

```bash
cd terraform
aws ecs describe-services \
  --cluster $(terraform output -raw ecs_cluster_name) \
  --services $(terraform output -raw ecs_service_name) \
  --region $(terraform output -raw aws_region) \
  --query 'services[0].{status:status,running:runningCount,desired:desiredCount}'
```

---

## Testing the Workflow

### Automated Test

Run the full four-eyes workflow test:
```bash
./scripts/test-process.sh
```

This script:
1. Authenticates as `jdoe`
2. Creates a travel request
3. Completes first approval as `jdoe`
4. Authenticates as `alex`
5. Completes second approval as `alex` (four-eyes principle)
6. Shows final process status

### Manual Test via API

1. **Get Authentication Token**:
   ```bash
   ALB_URL=$(cd terraform && terraform output -raw alb_url)
   KEYCLOAK_URL=$(cd terraform && terraform output -raw keycloak_realm_url)

   TOKEN=$(curl -s -X POST "${KEYCLOAK_URL}/protocol/openid-connect/token" \
     -d "client_id=kie-app" \
     -d "client_secret=secret" \
     -d "username=jdoe" \
     -d "password=password" \
     -d "grant_type=password" | jq -r '.access_token')
   ```

2. **Create Travel Request**:
   ```bash
   curl -X POST "${ALB_URL}travel" \
     -H "Authorization: Bearer ${TOKEN}" \
     -H "Content-Type: application/json" \
     -d '{
       "request": {
         "firstName": "John",
         "lastName": "Doe",
         "email": "john@example.com",
         "nationality": "US",
         "countryDestination": "France"
       }
     }'
   ```

3. **Access Swagger UI**: Open in browser:
   ```
   http://<alb-dns>/q/swagger-ui
   ```

### Test Users

| Username | Password | Roles | Purpose |
|----------|----------|-------|---------|
| jdoe | password | managers, HR, IT | First approver |
| alex | password | managers, HR, IT | Second approver |
| alice | password | HR | Non-manager user |
| admin | admin | admin, managers, HR, IT | Administrator |

---

## Monitoring & Troubleshooting

### View Application Logs

```bash
AWS_REGION=$(cd terraform && terraform output -raw aws_region)

# KIE Application logs
aws logs tail /ecs/kogito-foureyes --follow --region $AWS_REGION

# Keycloak logs (if deployed)
aws logs tail /ecs/kogito-foureyes-keycloak --follow --region $AWS_REGION
```

### Check ECS Task Status

```bash
cd terraform
CLUSTER=$(terraform output -raw ecs_cluster_name)
REGION=$(terraform output -raw aws_region)

# List running tasks
aws ecs list-tasks --cluster $CLUSTER --region $REGION

# Describe tasks
aws ecs describe-tasks --cluster $CLUSTER \
  --tasks $(aws ecs list-tasks --cluster $CLUSTER --region $REGION --query 'taskArns[0]' --output text) \
  --region $REGION
```

### Common Issues

#### Issue: ECS Tasks Won't Start

**Symptoms**: Tasks show STOPPED status, runningCount is 0

**Solutions**:
1. Check CloudWatch logs for errors
2. Verify ECR images exist: `aws ecr list-images --repository-name kogito-foureyes`
3. Check security group allows traffic on port 8080
4. Verify RDS is accessible from ECS tasks

#### Issue: Authentication Errors (401/403)

**Symptoms**: API calls return 401 Unauthorized

**Solutions**:
1. Verify Keycloak is healthy: `./scripts/check-keycloak.sh`
2. Check OIDC discovery endpoint is accessible
3. Verify token is not expired (default: 30 minutes)
4. Ensure user has `managers` role for task operations

#### Issue: Health Check Failures

**Symptoms**: ALB target shows unhealthy

**Solutions**:
1. Wait 3-5 minutes for application startup
2. Check `/q/health/live` endpoint manually
3. Verify database connectivity
4. Check CloudWatch logs for startup errors

#### Issue: Database Connection Errors

**Symptoms**: Logs show "Connection refused" to PostgreSQL

**Solutions**:
1. Verify RDS security group allows traffic from ECS security group
2. Check RDS instance status in AWS Console
3. Verify database credentials in Terraform variables

---

## Updating the Application

### Update Application Code

After modifying Java code or BPMN processes:

```bash
./scripts/update-service.sh
```

This will:
1. Rebuild Docker images
2. Push to ECR
3. Force ECS service redeployment

### Update Keycloak Realm Configuration

1. Edit `keycloak/kie-realm.json`
2. Rebuild Keycloak image:
   ```bash
   ./scripts/build-and-push-keycloak.sh
   ```
3. Force Keycloak service redeployment:
   ```bash
   cd terraform
   aws ecs update-service \
     --cluster $(terraform output -raw ecs_cluster_name) \
     --service $(terraform output -raw keycloak_service_name) \
     --force-new-deployment \
     --region $(terraform output -raw aws_region)
   ```

### Update Infrastructure

After modifying Terraform configuration:

```bash
cd terraform
terraform plan    # Review changes
terraform apply   # Apply changes
```

---

## Cleanup

**WARNING: This will permanently delete all resources including the database!**

```bash
./scripts/cleanup.sh
```

Type `yes` when prompted. This will:
1. Delete all ECR images
2. Destroy all Terraform-managed resources
3. Remove RDS database and all data

---

## Cost Estimation

### Monthly Cost Breakdown (us-east-1)

| Resource | Configuration | Estimated Cost |
|----------|---------------|----------------|
| RDS PostgreSQL | db.t4g.micro, 20GB | ~$15/month |
| ECS Fargate (KIE App) | 0.5 vCPU, 1GB, Spot | ~$8/month |
| ECS Fargate (Keycloak) | 0.5 vCPU, 1GB, Spot | ~$8/month |
| Application Load Balancer | Basic usage | ~$16/month |
| NAT Gateway | Basic usage | ~$32/month |
| ECR | <1GB storage | ~$0.10/month |
| CloudWatch Logs | 7-day retention | ~$1/month |
| **Total (Estimated)** | | **~$80/month** |

### Cost Optimization Tips

1. **Fargate Spot**: Already enabled, saves ~70% on compute
2. **RDS Instance**: Using smallest available (`db.t4g.micro`)
3. **Log Retention**: Set to 7 days to minimize storage costs
4. **Clean Up**: Run `./scripts/cleanup.sh` when not in use

---

## Project Structure

```
kie-10.1.0-fargate-and-security/
├── DEPLOY.md                       # This file
├── README.md                       # Lab overview
├── Dockerfile                      # KIE app container
├── pom.xml                         # Maven build
│
├── keycloak/
│   ├── Dockerfile                  # Keycloak with realm
│   └── kie-realm.json              # Pre-configured realm
│
├── scripts/
│   ├── deploy.sh                   # Full deployment
│   ├── update-service.sh           # Update existing deployment
│   ├── build-and-push.sh           # Build KIE app image
│   ├── build-and-push-keycloak.sh  # Build Keycloak image
│   ├── check-keycloak.sh           # Health check
│   ├── test-process.sh             # Workflow test
│   └── cleanup.sh                  # Destroy resources
│
├── terraform/
│   ├── main.tf                     # AWS resources
│   ├── variables.tf                # Input variables
│   ├── outputs.tf                  # Output values
│   └── terraform.tfvars.example    # Configuration template
│
└── src/
    ├── main/
    │   ├── java/                   # Java classes
    │   └── resources/
    │       ├── travel.bpmn         # Process definition
    │       ├── application.properties      # Dev config
    │       └── application-prod.properties # Prod config
    └── test/                       # Unit tests
```

---

## Support

For issues or questions:
1. Check the [Troubleshooting](#monitoring--troubleshooting) section
2. Review CloudWatch logs for error messages
3. Verify all prerequisites are installed correctly
