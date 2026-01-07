# Deployment Notes - HTTPS Configuration

## Summary of Changes (2026-01-06)

This document tracks the configuration changes made to enable HTTPS access with ACM certificates.

## Infrastructure Changes

### 1. HTTPS Support with ACM Certificates

**File:** `terraform/main.tf`

Added data sources for existing ACM certificates:
```terraform
data "aws_acm_certificate" "kie_app" {
  domain   = "kie.aletyx.dev"
  statuses = ["ISSUED"]
}

data "aws_acm_certificate" "keycloak" {
  domain   = "keycloak.aletyx.dev"
  statuses = ["ISSUED"]
}

data "aws_acm_certificate" "management_console" {
  domain   = "console.aletyx.dev"
  statuses = ["ISSUED"]
}
```

**Action Required:** Update these domain names to match your ACM certificates.

### 2. ALB Listener Configuration

Each of the three ALBs now has:

**HTTPS Listener (Port 443):**
- Forwards traffic to target groups
- Uses ACM certificate for SSL/TLS
- TLS policy: `ELBSecurityPolicy-TLS13-1-2-2021-06`

**HTTP Listener (Port 80):**
- Redirects all traffic to HTTPS (HTTP 301)
- No direct application access via HTTP

### 3. Internal Service Discovery

**File:** `terraform/main.tf` (line 44-45)

Added internal Keycloak URL for backend service-to-service communication:
```terraform
keycloak_internal_realm_url = var.deploy_keycloak ? "http://keycloak.local:8080/realms/kie" : var.external_oidc_url
```

This allows:
- **Browser traffic:** Uses public HTTPS URL (https://keycloak.aletyx.dev/realms/kie)
- **Backend traffic:** Uses internal service discovery (http://keycloak.local:8080/realms/kie)

### 4. Keycloak Database Fix

**File:** `terraform/main.tf` (line 889)

Changed Keycloak database connection:
```terraform
# Before:
value = "jdbc:postgresql://${aws_db_instance.postgres.endpoint}/keycloak"

# After:
value = "jdbc:postgresql://${aws_db_instance.postgres.endpoint}/kogito"
```

Both Keycloak and KIE app now share the same PostgreSQL database with separate schemas.

## Prerequisites for New Deployments

### 1. ACM Certificates (Required)

You must have ACM certificates created and validated for your domains BEFORE running Terraform:

```bash
# Create certificates in us-east-1
aws acm request-certificate \
  --domain-name kie.yourdomain.com \
  --validation-method DNS \
  --region us-east-1

aws acm request-certificate \
  --domain-name keycloak.yourdomain.com \
  --validation-method DNS \
  --region us-east-1

aws acm request-certificate \
  --domain-name console.yourdomain.com \
  --validation-method DNS \
  --region us-east-1
```

**Important:** Complete DNS validation before proceeding with Terraform deployment.

### 2. Route53 Configuration

Option A: Terraform manages DNS (Recommended for new deployments)
- Add Route53 resources to `terraform/main.tf`
- Automatically creates A records pointing to ALBs

Option B: Manual DNS management (Current setup)
- Create A records after Terraform deployment
- Point to ALB DNS names from Terraform outputs

### 3. Update Domain Names in Terraform

Edit `terraform/main.tf` lines 17-29 to match your domains:
```terraform
data "aws_acm_certificate" "kie_app" {
  domain   = "kie.yourdomain.com"  # <-- CHANGE THIS
  statuses = ["ISSUED"]
}
```

Also update in `keycloak/Dockerfile` lines 23-24:
```dockerfile
"--hostname=https://keycloak.yourdomain.com", \
"--hostname-admin=https://keycloak.yourdomain.com", \
```

## Deployment Steps

### First-Time Deployment

1. **Request ACM certificates** (see Prerequisites above)
2. **Validate certificates** via DNS records
3. **Update domain names** in `terraform/main.tf` and `keycloak/Dockerfile`
4. **Configure terraform.tfvars**
   ```bash
   cp terraform/terraform.tfvars.example terraform/terraform.tfvars
   # Edit with your configuration
   ```
5. **Run deployment script**
   ```bash
   ./scripts/deploy.sh
   ```
6. **Configure DNS records** (if not using Terraform-managed Route53)
   ```bash
   # Get ALB DNS names
   cd terraform
   terraform output

   # Create Route53 A records (alias) pointing to ALB DNS names
   ```

### Redeployment (After Infrastructure Exists)

```bash
# Pull latest changes
git pull

# Deploy updated configuration
./scripts/deploy.sh
```

## Access URLs

After deployment with HTTPS:

- **KIE Application:** https://kie.aletyx.dev
  - Swagger UI: https://kie.aletyx.dev/q/swagger-ui
  - GraphQL UI: https://kie.aletyx.dev/q/graphql-ui
  - Health Check: https://kie.aletyx.dev/q/health

- **Keycloak:** https://keycloak.aletyx.dev/admin
  - Admin user: `admin` (password from terraform.tfvars)

- **Management Console:** https://console.aletyx.dev

- **Test Users:**
  - `jdoe` / `password` (roles: managers, IT, HR) - Can approve
  - `alex` / `password` (roles: managers, IT, HR) - Can approve
  - `alice` / `password` (roles: HR) - Cannot approve

## Common Issues & Solutions

### Certificate Error (ERR_CERT_COMMON_NAME_INVALID)

**Cause:** DNS cache pointing to old/wrong ALB

**Solution:**
```bash
# Clear DNS cache
sudo dscacheutil -flushcache
sudo killall -HUP mDNSResponder

# Or add to /etc/hosts temporarily
sudo nano /etc/hosts
# Add: (get IPs from dig +short <alb-dns-name>)
54.157.243.69 kie.yourdomain.com
```

### HTTP 401 Instead of Login Redirect

**Solution:** Access Management Console first (https://console.yourdomain.com), which handles OIDC redirect better.

### DNS Not Propagating

**Solution:**
- Wait 5-60 minutes for global DNS propagation
- Use `/etc/hosts` as temporary workaround
- Verify Route53 records point to current ALB DNS names

## Architecture Diagram

```
                      Internet (HTTPS)
                            │
                            ▼
                    ┌───────────────┐
                    │  AWS Route53  │
                    │  DNS Records  │
                    └───────────────┘
                            │
         ┌──────────────────┼──────────────────┐
         │                  │                  │
         ▼                  ▼                  ▼
    ┌────────┐         ┌────────┐        ┌────────┐
    │ KIE ALB│         │ KC ALB │        │ MC ALB │
    │ HTTPS  │         │ HTTPS  │        │ HTTPS  │
    │(Port443)│        │(Port443)│       │(Port443)│
    └────────┘         └────────┘        └────────┘
         │                  │                  │
    HTTP redirect      HTTP redirect     HTTP redirect
    (Port 80)          (Port 80)         (Port 80)
         │                  │                  │
         ▼                  ▼                  ▼
    ┌─────────┐        ┌─────────┐       ┌─────────┐
    │ ECS Task│        │ ECS Task│       │ ECS Task│
    │ KIE App │◄───────┤Keycloak │       │  Mgmt   │
    │         │  OIDC  │         │       │ Console │
    └─────────┘        └─────────┘       └─────────┘
         │                  │
         └──────┬───────────┘
                ▼
         ┌──────────────┐
         │ RDS Postgres │
         │  (kogito DB) │
         └──────────────┘
```

## Files Modified

- `terraform/main.tf` - HTTPS listeners, ACM certificates, internal URLs, database fix
- `README.md` - Prerequisites, troubleshooting sections
- `DEPLOYMENT_NOTES.md` - This file

## Commits

- `0769984` - Add HTTPS support with ACM certificates and fix Keycloak database configuration
- `68b1921` - Document HTTPS prerequisites and add DNS/certificate troubleshooting

## Next Steps for Production

1. **Custom Domain:** Replace `aletyx.dev` with your domain
2. **Certificate Validation:** Ensure ACM certificates are validated
3. **Instance Sizing:** Review and adjust based on load requirements
4. **Monitoring:** Set up CloudWatch alarms for ALB and ECS metrics
5. **Backup:** Configure RDS automated backups and snapshots
6. **Security:** Review security groups, enable VPC flow logs
7. **Cost Optimization:** Consider Reserved Instances or Savings Plans
