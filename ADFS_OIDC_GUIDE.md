# ADFS OIDC Integration Guide

This guide explains how ADFS OpenID Connect (OIDC) works and how to configure it for the KIE Four Eyes application.

## Table of Contents

1. [Understanding ADFS OIDC](#understanding-adfs-oidc)
2. [ADFS vs Keycloak Comparison](#adfs-vs-keycloak-comparison)
3. [ADFS Configuration Steps](#adfs-configuration-steps)
4. [Testing ADFS OIDC](#testing-adfs-oidc)
5. [KIE Application Configuration](#kie-application-configuration)
6. [Troubleshooting](#troubleshooting)

---

## Understanding ADFS OIDC

### What is OIDC?

OpenID Connect (OIDC) is an authentication layer built on top of OAuth 2.0. It allows applications to:
1. Verify user identity
2. Get basic user profile information
3. Use standard JWT tokens for authentication

### ADFS OIDC Endpoints

ADFS exposes several standard OIDC endpoints:

```
Base URL: https://adfs.yourdomain.com/adfs

Discovery Document:
  https://adfs.yourdomain.com/adfs/.well-known/openid-configuration

Authorization Endpoint:
  https://adfs.yourdomain.com/adfs/oauth2/authorize

Token Endpoint:
  https://adfs.yourdomain.com/adfs/oauth2/token

UserInfo Endpoint:
  https://adfs.yourdomain.com/adfs/userinfo

JWKS (Public Keys):
  https://adfs.yourdomain.com/adfs/discovery/keys
```

### OIDC Flow for Web Applications

```
1. User clicks "Login" in KIE app
2. App redirects to ADFS authorization endpoint
3. User logs in with Active Directory credentials
4. ADFS redirects back with authorization code
5. App exchanges code for access token and ID token
6. App uses tokens to authenticate requests
```

---

## ADFS vs Keycloak Comparison

Understanding the differences helps with configuration:

| Feature | Keycloak | ADFS |
|---------|----------|------|
| **Discovery URL** | `/realms/kie/.well-known/openid-configuration` | `/adfs/.well-known/openid-configuration` |
| **Auth Endpoint** | `/realms/kie/protocol/openid-connect/auth` | `/adfs/oauth2/authorize` |
| **Token Endpoint** | `/realms/kie/protocol/openid-connect/token` | `/adfs/oauth2/token` |
| **User Source** | Keycloak database | Active Directory |
| **Roles/Groups** | Defined in Keycloak realm | AD Security Groups |
| **Client Secret** | Set in Keycloak client config | Set in ADFS application config |
| **Scopes** | Custom scopes available | Standard OIDC scopes |

### Configuration Mapping

**Keycloak Setup:**
```hcl
OIDC_AUTH_SERVER_URL = "https://keycloak.aletyx.dev/realms/kie"
OIDC_CLIENT_ID       = "kie-app"
OIDC_CLIENT_SECRET   = "secret"
```

**ADFS Setup:**
```hcl
OIDC_AUTH_SERVER_URL = "https://adfs.customer.com/adfs/oauth2"
OIDC_CLIENT_ID       = "kie-app"  # Configured in ADFS
OIDC_CLIENT_SECRET   = "generated-by-adfs"
```

---

## ADFS Configuration Steps

### Prerequisites

1. **ADFS Server Requirements:**
   - Windows Server 2016 or later
   - ADFS 4.0 or later (for full OIDC support)
   - SSL certificate for ADFS
   - Access to ADFS Management Console

2. **Active Directory Groups:**
   Create AD security groups for KIE roles:
   - `KIE-Managers` - Users who can approve requests
   - `KIE-HR` - HR department users
   - `KIE-IT` - IT department users

### Step 1: Check ADFS OIDC Discovery

First, verify ADFS is accessible and OIDC-enabled:

```bash
# Test discovery endpoint (replace with your ADFS URL)
curl https://adfs.customer.com/adfs/.well-known/openid-configuration

# Expected response includes:
{
  "issuer": "https://adfs.customer.com/adfs",
  "authorization_endpoint": "https://adfs.customer.com/adfs/oauth2/authorize",
  "token_endpoint": "https://adfs.customer.com/adfs/oauth2/token",
  "userinfo_endpoint": "https://adfs.customer.com/adfs/userinfo",
  "jwks_uri": "https://adfs.customer.com/adfs/discovery/keys",
  "response_types_supported": ["code", "id_token", "token"],
  "scopes_supported": ["openid", "profile", "email"],
  ...
}
```

If this fails, ADFS may not be configured for OIDC or is not accessible.

### Step 2: Add Application in ADFS

**Using PowerShell on ADFS Server:**

```powershell
# Connect to ADFS
Import-Module ADFS

# Create Application Group
Add-AdfsApplicationGroup -Name "KIE Four Eyes" `
    -ApplicationGroupIdentifier "kie-foureyes"

# Add Web Application (Server Application)
Add-AdfsServerApplication -Name "KIE Application" `
    -ApplicationGroupIdentifier "kie-foureyes" `
    -Identifier "kie-app" `
    -RedirectUri @(
        "https://kie.customer.com/*",
        "https://kie-adfs.aletyx.dev/*",
        "https://console-adfs.aletyx.dev/*"
    ) `
    -GenerateClientSecret

# The above command outputs a Client Secret - SAVE THIS!
# Example output:
# ClientSecret : abc123def456...

# Grant permissions
Grant-AdfsApplicationPermission -ClientRoleIdentifier "kie-app" `
    -ServerRoleIdentifier "kie-app" `
    -ScopeNames @("openid", "profile", "email")
```

**Using ADFS Management Console (GUI):**

1. Open **ADFS Management**
2. Navigate to **Application Groups** → **Add Application Group**
3. Name: "KIE Four Eyes"
4. Select **Server application accessing a web API**
5. Click **Next**

**Server Application Settings:**
- **Client Identifier:** `kie-app`
- **Redirect URI:**
  - `https://kie-adfs.aletyx.dev/*`
  - `https://console-adfs.aletyx.dev/*`
- Click **Generate Secret** and copy it
- Click **Next**

**Configure Web API:**
- **Identifier:** `kie-app`
- **Access Control Policy:** Choose appropriate policy
- Click **Next**

**Application Permissions:**
- Select: `openid`, `profile`, `email`
- Click **Next** → **Close**

### Step 3: Configure Claims

ADFS needs to send specific claims in the JWT token:

**PowerShell Configuration:**

```powershell
# Get the Web API
$WebApi = Get-AdfsWebApiApplication -Identifier "kie-app"

# Add claim rules
$rules = @'
@RuleName = "Send LDAP Attributes"
c:[Type == "http://schemas.microsoft.com/ws/2008/06/identity/claims/windowsaccountname"]
 => issue(store = "Active Directory",
    types = ("http://schemas.xmlsoap.org/ws/2005/05/identity/claims/emailaddress",
             "http://schemas.xmlsoap.org/ws/2005/05/identity/claims/givenname",
             "http://schemas.xmlsoap.org/ws/2005/05/identity/claims/surname",
             "http://schemas.xmlsoap.org/ws/2005/05/identity/claims/upn"),
    query = ";mail,givenName,sn,userPrincipalName;{0}",
    param = c.Value);

@RuleName = "Send Group Membership"
c:[Type == "http://schemas.microsoft.com/ws/2008/06/identity/claims/windowsaccountname",
   Issuer == "AD AUTHORITY"]
 => add(store = "Active Directory",
    types = ("http://schemas.xmlsoap.org/ws/2005/05/identity/claims/group"),
    query = ";tokenGroups;{0}",
    param = c.Value);

@RuleName = "Transform Groups to Roles"
c:[Type == "http://schemas.xmlsoap.org/ws/2005/05/identity/claims/group",
   Value =~ "(?i)^KIE-"]
 => issue(Type = "groups",
    Value = RegExReplace(c.Value, "KIE-", ""));
'@

Set-AdfsWebApiApplication -TargetIdentifier "kie-app" `
    -IssuanceTransformRules $rules
```

**Expected JWT Claims:**

After configuration, JWT tokens should contain:

```json
{
  "aud": "kie-app",
  "iss": "https://adfs.customer.com/adfs",
  "sub": "john.doe@customer.com",
  "preferred_username": "jdoe",
  "email": "john.doe@customer.com",
  "groups": ["managers", "IT", "HR"],
  "given_name": "John",
  "family_name": "Doe"
}
```

### Step 4: Test User Setup

Add test users to appropriate AD groups:

```powershell
# Add users to KIE groups
Add-ADGroupMember -Identity "KIE-Managers" -Members "jdoe", "asmith"
Add-ADGroupMember -Identity "KIE-HR" -Members "jdoe", "asmith", "ajohnson"
Add-ADGroupMember -Identity "KIE-IT" -Members "jdoe", "asmith"

# Verify membership
Get-ADGroupMember -Identity "KIE-Managers" | Select-Object Name
```

---

## Testing ADFS OIDC

### Test 1: Discovery Endpoint

```bash
curl -s https://adfs.customer.com/adfs/.well-known/openid-configuration | jq .
```

**✅ Success:** JSON response with endpoints
**❌ Failure:** Connection error, 404, or invalid JSON

### Test 2: Client Credentials Flow

Test that your client ID and secret work:

```bash
# Set variables
ADFS_URL="https://adfs.customer.com/adfs"
CLIENT_ID="kie-app"
CLIENT_SECRET="your-generated-secret"

# Request token
curl -X POST "${ADFS_URL}/oauth2/token" \
  -H "Content-Type: application/x-www-form-urlencoded" \
  -d "grant_type=client_credentials" \
  -d "client_id=${CLIENT_ID}" \
  -d "client_secret=${CLIENT_SECRET}" \
  -d "scope=openid" | jq .
```

**✅ Success:** Returns access_token and id_token
**❌ Failure:** 401 Unauthorized (check client ID/secret)

### Test 3: Authorization Code Flow (Manual)

1. **Build authorization URL:**

```bash
ADFS_URL="https://adfs.customer.com/adfs"
CLIENT_ID="kie-app"
REDIRECT_URI="https://console-adfs.aletyx.dev/callback"
STATE="random-state-value"

AUTH_URL="${ADFS_URL}/oauth2/authorize?response_type=code&client_id=${CLIENT_ID}&redirect_uri=${REDIRECT_URI}&scope=openid%20profile%20email&state=${STATE}"

echo "Open this URL in browser:"
echo "$AUTH_URL"
```

2. **Open URL in browser**
3. **Log in with AD credentials**
4. **Should redirect to redirect_uri with authorization code**

```
https://console-adfs.aletyx.dev/callback?code=ABC123...&state=random-state-value
```

5. **Exchange code for tokens:**

```bash
CODE="ABC123..."  # From redirect
CLIENT_ID="kie-app"
CLIENT_SECRET="your-secret"
REDIRECT_URI="https://console-adfs.aletyx.dev/callback"

curl -X POST "${ADFS_URL}/oauth2/token" \
  -H "Content-Type: application/x-www-form-urlencoded" \
  -d "grant_type=authorization_code" \
  -d "code=${CODE}" \
  -d "client_id=${CLIENT_ID}" \
  -d "client_secret=${CLIENT_SECRET}" \
  -d "redirect_uri=${REDIRECT_URI}" | jq .
```

6. **Decode the ID token:**

```bash
# Copy id_token from response
ID_TOKEN="eyJ..."

# Decode (get payload part)
echo "$ID_TOKEN" | cut -d. -f2 | base64 -d 2>/dev/null | jq .
```

**Verify claims:**
- ✅ `sub` (subject) present
- ✅ `email` present
- ✅ `preferred_username` present
- ✅ `groups` contains your AD groups (e.g., "managers", "IT", "HR")

---

## KIE Application Configuration

### Environment Variables for ADFS

In `terraform-adfs.tfvars`:

```hcl
# Basic Configuration
project_name      = "kogito-foureyes-adfs"
deploy_keycloak   = false

# ADFS OIDC Configuration
external_oidc_url = "https://adfs.customer.com/adfs/oauth2"
oidc_secret       = "your-adfs-generated-secret"

# Domains
kie_app_domain            = "kie-adfs.aletyx.dev"
management_console_domain = "console-adfs.aletyx.dev"
```

### Application Properties

The KIE application uses Quarkus OIDC. Key configuration in `application-prod.properties`:

```properties
# OIDC Configuration (set via environment variables)
quarkus.oidc.auth-server-url=${OIDC_AUTH_SERVER_URL}
quarkus.oidc.client-id=kie-app
quarkus.oidc.credentials.secret=${OIDC_SECRET}

# Token Configuration
quarkus.oidc.token.issuer=${OIDC_AUTH_SERVER_URL}
quarkus.oidc.token.audience=kie-app

# Role Mapping - Read roles from 'groups' claim
quarkus.oidc.roles.source=accesstoken
quarkus.oidc.roles.role-claim-path=groups

# Connection Settings
quarkus.oidc.connection-delay=30s
quarkus.oidc.connection-retry-count=5
```

### Role Mapping

The application expects these roles:
- `managers` - Can approve requests (required for Four Eyes)
- `IT` - IT department access
- `HR` - HR department access

**ADFS Groups → Application Roles:**

| AD Group | Application Role | Permission |
|----------|-----------------|------------|
| KIE-Managers | managers | Approve requests |
| KIE-IT | IT | IT access |
| KIE-HR | HR | HR access |

---

## Troubleshooting

### Issue: Discovery endpoint returns 404

**Cause:** ADFS OIDC not enabled or wrong URL

**Solution:**
```powershell
# On ADFS server, verify OIDC is enabled
Get-AdfsProperties | Select-Object EnableOAuthDeviceFlow

# Enable if needed
Set-AdfsProperties -EnableOAuthDeviceFlow $true
```

### Issue: "invalid_client" error

**Cause:** Client ID or secret incorrect

**Solution:**
```powershell
# List applications
Get-AdfsServerApplication

# Get specific application
Get-AdfsServerApplication -Identifier "kie-app"

# Regenerate secret if needed
Set-AdfsServerApplication -TargetIdentifier "kie-app" -RegenerateClientSecret
```

### Issue: User successfully logs in but gets 403 Forbidden

**Cause:** JWT token missing required claims or groups

**Solution:**

1. **Check token claims:**
```bash
# Get token and decode
echo "$ID_TOKEN" | cut -d. -f2 | base64 -d | jq .
```

2. **Verify user's AD group membership:**
```powershell
Get-ADUser -Identity "jdoe" -Properties MemberOf |
  Select-Object -ExpandProperty MemberOf
```

3. **Verify claim rules in ADFS:**
```powershell
Get-AdfsWebApiApplication -Identifier "kie-app" |
  Select-Object -ExpandProperty IssuanceTransformRules
```

### Issue: Token validation fails - "Invalid issuer"

**Cause:** OIDC_AUTH_SERVER_URL doesn't match token issuer

**Solution:**

Check token issuer:
```bash
echo "$ID_TOKEN" | cut -d. -f2 | base64 -d | jq .iss
# Should match: "https://adfs.customer.com/adfs"
```

Update terraform-adfs.tfvars:
```hcl
# Must match ADFS issuer exactly (including /oauth2 or not)
external_oidc_url = "https://adfs.customer.com/adfs/oauth2"
```

### Issue: CORS errors in browser

**Cause:** ADFS not allowing web application origin

**Solution:**

Add allowed origins in ADFS:
```powershell
Set-AdfsWebApiApplication -TargetIdentifier "kie-app" `
    -AllowedClientTypes "Public", "Confidential" `
    -AdditionalAuthenticationRules ""
```

### Issue: "groups" claim not in token

**Cause:** Issuance transform rules not configured

**Solution:** See [Step 3: Configure Claims](#step-3-configure-claims) above

---

## Quick Reference

### Common ADFS PowerShell Commands

```powershell
# List all application groups
Get-AdfsApplicationGroup

# Get application details
Get-AdfsServerApplication -Identifier "kie-app"
Get-AdfsWebApiApplication -Identifier "kie-app"

# View claim rules
Get-AdfsWebApiApplication -Identifier "kie-app" |
  Select-Object IssuanceTransformRules

# Regenerate client secret
Set-AdfsServerApplication -TargetIdentifier "kie-app" -RegenerateClientSecret

# Test ADFS endpoints
Test-AdfsServerToken -TargetUri "https://adfs.customer.com/adfs"
```

### Testing Checklist

- [ ] Discovery endpoint returns valid JSON
- [ ] Client credentials flow returns tokens
- [ ] Authorization URL redirects to login page
- [ ] After login, redirects back with code
- [ ] Token exchange returns valid tokens
- [ ] ID token contains required claims (sub, email, preferred_username, groups)
- [ ] Groups claim contains correct AD groups
- [ ] User can access KIE application
- [ ] User with "managers" group can approve requests

---

## Next Steps

1. **Set up ADFS application** following Step 2 above
2. **Configure claims** following Step 3 above
3. **Test with curl** following Testing section
4. **Create ACM certificates** for ADFS domains
5. **Configure terraform-adfs.tfvars** with your values
6. **Deploy with `./scripts/deploy-adfs.sh`**
7. **Access and test:** https://console-adfs.aletyx.dev/

## Additional Resources

- [ADFS OpenID Connect Documentation](https://docs.microsoft.com/en-us/windows-server/identity/ad-fs/development/ad-fs-openid-connect-oauth-concepts)
- [Quarkus OIDC Guide](https://quarkus.io/guides/security-openid-connect)
- [JWT Debugger](https://jwt.io) - Decode and inspect JWT tokens
- [OAuth 2.0 Playground](https://www.oauth.com/playground/) - Test OAuth flows
