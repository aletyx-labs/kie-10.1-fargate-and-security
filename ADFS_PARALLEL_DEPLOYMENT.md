# ADFS Parallel Deployment Guide

This guide explains how to deploy a second instance of the KIE Four Eyes application using ADFS for authentication, running in parallel with the existing Keycloak deployment.

## Architecture: Parallel Deployments

```
┌─────────────────────────────────────────────────────────────┐
│                    AWS Account (us-east-1)                  │
├─────────────────────────────────────────────────────────────┤
│                                                             │
│  ┌───────────────────────────────────────────────────┐    │
│  │ Keycloak Deployment (kogito-foureyes)             │    │
│  ├───────────────────────────────────────────────────┤    │
│  │ - kie.aletyx.dev                                  │    │
│  │ - console.aletyx.dev                              │    │
│  │ - keycloak.aletyx.dev                             │    │
│  │ - RDS: kogito-foureyes-db                         │    │
│  │ - ECS Cluster: kogito-foureyes-cluster            │    │
│  └───────────────────────────────────────────────────┘    │
│                                                             │
│  ┌───────────────────────────────────────────────────┐    │
│  │ ADFS Deployment (kogito-foureyes-adfs)            │    │
│  ├───────────────────────────────────────────────────┤    │
│  │ - kie-adfs.aletyx.dev                             │    │
│  │ - console-adfs.aletyx.dev                         │    │
│  │ - RDS: kogito-foureyes-adfs-db                    │    │
│  │ - ECS Cluster: kogito-foureyes-adfs-cluster       │    │
│  │ - External ADFS: adfs.customer.com                │    │
│  └───────────────────────────────────────────────────┘    │
│                                                             │
└─────────────────────────────────────────────────────────────┘
```

## Prerequisites

### 1. ACM Certificates for ADFS Deployment

Request and validate certificates for your ADFS deployment domains:

```bash
aws acm request-certificate \
  --domain-name kie-adfs.aletyx.dev \
  --validation-method DNS \
  --region us-east-1

aws acm request-certificate \
  --domain-name console-adfs.aletyx.dev \
  --validation-method DNS \
  --region us-east-1

# Validate via DNS (follow ACM console instructions)
```

### 2. ADFS Configuration

Configure an ADFS application with these settings:

**Client Configuration:**
- **Client ID:** `kie-app` (or custom)
- **Client Secret:** Generate a secure secret
- **Grant Types:** `authorization_code`, `refresh_token`
- **Redirect URIs:**
  ```
  https://kie-adfs.aletyx.dev/*
  https://console-adfs.aletyx.dev/*
  ```

**Claims Configuration:**
ADFS must provide these claims in JWT tokens:
- `sub` - User identifier
- `preferred_username` - Username
- `email` - User email
- `groups` - Group memberships (for roles)

**Group/Role Mapping:**
Map ADFS groups to KIE roles:
- `managers` - Required for approval actions
- `IT` - IT department
- `HR` - HR department

### 3. ADFS Discovery Endpoint

Verify your ADFS OpenID Connect discovery endpoint is accessible:
```bash
curl https://adfs.customer.com/adfs/.well-known/openid-configuration
```

## Step-by-Step Deployment

### Step 1: Prepare ADFS Configuration

Create your ADFS-specific terraform variables:

```bash
cd terraform
cp terraform-adfs.tfvars.example terraform-adfs.tfvars
nano terraform-adfs.tfvars
```

Update with your values:
```hcl
project_name      = "kogito-foureyes-adfs"
deploy_keycloak   = false
external_oidc_url = "https://adfs.customer.com/adfs/oauth2"
oidc_secret       = "your-adfs-client-secret"
```

### Step 2: Update ACM Certificate References

You have two options:

**Option A: Modify main.tf directly (Simple)**

Edit `terraform/main.tf` lines 17-29 to use variables:

```terraform
# Replace hardcoded domains with variables
data "aws_acm_certificate" "kie_app" {
  domain   = var.kie_app_domain
  statuses = ["ISSUED"]
}

data "aws_acm_certificate" "management_console" {
  domain   = var.management_console_domain
  statuses = ["ISSUED"]
}

# Remove keycloak certificate when deploy_keycloak = false
data "aws_acm_certificate" "keycloak" {
  count    = var.deploy_keycloak ? 1 : 0
  domain   = var.keycloak_domain
  statuses = ["ISSUED"]
}
```

Then add to `terraform/variables.tf`:
```terraform
variable "kie_app_domain" {
  description = "Domain for KIE application"
  type        = string
  default     = "kie.aletyx.dev"
}

variable "management_console_domain" {
  description = "Domain for Management Console"
  type        = string
  default     = "console.aletyx.dev"
}

variable "keycloak_domain" {
  description = "Domain for Keycloak (only used when deploy_keycloak=true)"
  type        = string
  default     = "keycloak.aletyx.dev"
}
```

**Option B: Use Terraform Workspaces (Recommended for parallel deployments)**

```bash
# Current deployment uses 'default' workspace
cd terraform

# Create new workspace for ADFS
terraform workspace new adfs

# Switch between deployments
terraform workspace select default   # Keycloak deployment
terraform workspace select adfs       # ADFS deployment

# List workspaces
terraform workspace list
```

### Step 3: Deploy ADFS Infrastructure

```bash
cd terraform

# Switch to ADFS workspace
terraform workspace select adfs

# Initialize (if needed)
terraform init

# Plan with ADFS config
terraform plan -var-file="terraform-adfs.tfvars" -out=tfplan-adfs

# Review the plan
# Should create NEW resources (different project_name)
# Should NOT modify existing Keycloak deployment

# Apply
terraform apply tfplan-adfs
```

### Step 4: Build and Push ADFS-Specific Images

The KIE application image is the same, but you may want separate tags:

```bash
# Build with ADFS tag
cd /Users/timwuthenow/aws-test/kie-10.1-fargate-and-security

# Login to ECR
aws ecr get-login-password --region us-east-1 | docker login --username AWS --password-stdin 424438299555.dkr.ecr.us-east-1.amazonaws.com

# Build and tag
docker build -t 424438299555.dkr.ecr.us-east-1.amazonaws.com/kogito-foureyes-adfs:latest .

# Push
docker push 424438299555.dkr.ecr.us-east-1.amazonaws.com/kogito-foureyes-adfs:latest
```

Or modify the build script to accept a parameter:

```bash
# Create scripts/deploy-adfs.sh
./scripts/deploy-adfs.sh
```

### Step 5: Configure DNS Records

Create Route53 A records pointing to the new ADFS ALBs:

```bash
# Get ALB DNS names
cd terraform
terraform workspace select adfs
terraform output

# Create A records (alias) in Route53:
# kie-adfs.aletyx.dev -> kogito-foureyes-adfs-kie-alb-XXXXX.us-east-1.elb.amazonaws.com
# console-adfs.aletyx.dev -> kogito-foureyes-adfs-mc-alb-XXXXX.us-east-1.elb.amazonaws.com
```

### Step 6: Verify ADFS Integration

Test the OIDC flow:

```bash
# Check KIE app can reach ADFS discovery endpoint
curl -k https://kie-adfs.aletyx.dev/q/health

# Check logs for OIDC connection
aws logs tail /ecs/kogito-foureyes-adfs --follow --region us-east-1
```

Expected log output:
```
INFO  [io.quarkus] foureyes-principle 10.1.0 on JVM started in XXXs
INFO  [io.quarkus.oidc] OIDC Server is available at https://adfs.customer.com/adfs/oauth2
```

### Step 7: Test Authentication Flow

1. **Access Management Console:**
   ```
   https://console-adfs.aletyx.dev/
   ```

2. **Should redirect to ADFS login page**

3. **Log in with ADFS credentials**

4. **Should redirect back to Management Console**

5. **Verify JWT token contains required claims:**
   - Open browser dev tools → Application → Cookies
   - Find `q_session` or OIDC token
   - Decode JWT at jwt.io
   - Verify claims: `sub`, `preferred_username`, `email`, `groups`

## Managing Both Deployments

### Switching Between Deployments

```bash
cd terraform

# Work on Keycloak deployment
terraform workspace select default
terraform plan -var-file="terraform.tfvars"

# Work on ADFS deployment
terraform workspace select adfs
terraform plan -var-file="terraform-adfs.tfvars"
```

### Viewing Status

```bash
# List all ECS clusters
aws ecs list-clusters --region us-east-1

# Keycloak deployment
aws ecs describe-services \
  --cluster kogito-foureyes-cluster \
  --services kogito-foureyes-service \
  --region us-east-1

# ADFS deployment
aws ecs describe-services \
  --cluster kogito-foureyes-adfs-cluster \
  --services kogito-foureyes-adfs-service \
  --region us-east-1
```

### Cost Management

Both deployments running simultaneously will approximately **double** your costs:

**Per deployment:**
- RDS db.t4g.micro: ~$15/month
- ECS Fargate (2-3 tasks): ~$30-45/month
- ALB (2): ~$32/month
- **Total: ~$77-92/month per deployment**

**Both deployments: ~$154-184/month**

To save costs, stop services when not in use:

```bash
# Stop ADFS deployment
aws ecs update-service \
  --cluster kogito-foureyes-adfs-cluster \
  --service kogito-foureyes-adfs-service \
  --desired-count 0 \
  --region us-east-1

aws rds stop-db-instance \
  --db-instance-identifier kogito-foureyes-adfs-db \
  --region us-east-1
```

## Comparison Testing

### Side-by-Side Access

| Feature | Keycloak Deployment | ADFS Deployment |
|---------|-------------------|-----------------|
| KIE App | https://kie.aletyx.dev | https://kie-adfs.aletyx.dev |
| Console | https://console.aletyx.dev | https://console-adfs.aletyx.dev |
| Auth | https://keycloak.aletyx.dev | https://adfs.customer.com |
| Users | jdoe, alex, alice | ADFS directory users |

### Testing Workflow

1. **Create Process in Keycloak version:**
   ```bash
   curl -X POST https://kie.aletyx.dev/process/start \
     -H "Authorization: Bearer $KC_TOKEN" \
     -H "Content-Type: application/json" \
     -d '{"amount": 1000}'
   ```

2. **Create Same Process in ADFS version:**
   ```bash
   curl -X POST https://kie-adfs.aletyx.dev/process/start \
     -H "Authorization: Bearer $ADFS_TOKEN" \
     -H "Content-Type: application/json" \
     -d '{"amount": 1000}'
   ```

3. **Compare behavior, performance, user experience**

## Troubleshooting ADFS Integration

### Issue: "Failed to get token from identity provider"

**Cause:** ADFS not providing required claims or incorrect client configuration

**Solution:**
1. Verify ADFS claims configuration includes all required claims
2. Check ADFS logs for authentication attempts
3. Verify client secret matches between ADFS and terraform config
4. Test ADFS token endpoint directly:
   ```bash
   curl -X POST https://adfs.customer.com/adfs/oauth2/token \
     -d "grant_type=client_credentials" \
     -d "client_id=kie-app" \
     -d "client_secret=your-secret" \
     -d "scope=openid"
   ```

### Issue: "User not authorized" after successful login

**Cause:** User's ADFS groups not mapped to KIE roles

**Solution:**
1. Verify user has `managers` group in ADFS
2. Check JWT token includes `groups` claim
3. Verify KIE application is reading groups from correct claim:
   ```properties
   quarkus.oidc.roles.source=accesstoken
   quarkus.oidc.roles.role-claim-path=groups
   ```

### Issue: Token validation fails

**Cause:** ADFS issuer or audience mismatch

**Solution:**
1. Check KIE logs for exact error
2. Verify `OIDC_AUTH_SERVER_URL` matches ADFS issuer
3. Check if ADFS requires specific audience (`aud`) claim
4. May need to add audience mapper in ADFS

## Cleanup

### Remove ADFS Deployment Only

```bash
cd terraform
terraform workspace select adfs
terraform destroy -var-file="terraform-adfs.tfvars"
```

### Remove Both Deployments

```bash
# Remove ADFS
cd terraform
terraform workspace select adfs
terraform destroy -var-file="terraform-adfs.tfvars"

# Remove Keycloak
terraform workspace select default
terraform destroy -var-file="terraform.tfvars"
```

## Next Steps

1. **Deploy and test ADFS integration**
2. **Compare authentication flows between Keycloak and ADFS**
3. **Document any ADFS-specific configuration requirements**
4. **Identify which solution better fits customer requirements**
5. **Consider creating automated comparison tests**

## Files to Create

1. `terraform/terraform-adfs.tfvars` - Your ADFS configuration
2. `scripts/deploy-adfs.sh` - Automated ADFS deployment script
3. `scripts/test-adfs.sh` - Automated testing script for ADFS version

## References

- [ADFS OpenID Connect Documentation](https://docs.microsoft.com/en-us/windows-server/identity/ad-fs/development/ad-fs-openid-connect-oauth-concepts)
- [Quarkus OIDC Configuration](https://quarkus.io/guides/security-openid-connect)
- [Terraform Workspaces](https://developer.hashicorp.com/terraform/language/state/workspaces)
