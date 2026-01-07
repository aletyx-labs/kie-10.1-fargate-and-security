# Claude Code Context for ADFS POC

## Project Purpose

This is a disposable ADFS (Active Directory Federation Services) environment for:
- Replicating customer OIDC issues that cannot be reproduced with Keycloak
- Testing ADFS-specific OIDC behavior and quirks
- Debugging authentication flows against real Microsoft ADFS

## Architecture

Single Windows Server 2022 EC2 instance running:
- Active Directory Domain Services (AD DS) as a domain controller
- Active Directory Federation Services (ADFS) for OIDC/OAuth2/SAML

All in one box for simplicity and cost. Not production architecture, purely for POC/testing.

## Key Files

### Terraform
- `terraform/main.tf` - Core AWS infrastructure
- `terraform/variables.tf` - All configurable inputs
- `terraform/outputs.tf` - Useful outputs (URLs, commands)
- `terraform/scripts/bootstrap.ps1` - Windows setup automation

### Bootstrap Script State Machine
The PowerShell bootstrap handles Windows reboots via states:
1. `INITIAL` - Install AD DS, set hostname
2. `PROMOTING_DC` - Post-reboot, wait for AD, create users
3. `INSTALLING_ADFS` - Install ADFS role, create cert, configure farm
4. `CONFIGURING_OIDC` - Create application group, server app, web API, claims
5. `FINALIZING` - Enable endpoints, write summary
6. `COMPLETE` - Done
7. `ERROR` - Something failed

State is persisted in `C:\setup-state.txt` on the Windows instance.

## Common Modifications

### Add new redirect URIs
In `terraform.tfvars`:
```hcl
oidc_redirect_uris = [
  "http://localhost:8080/callback",
  "https://newapp.example.com/oauth/callback"
]
```
Then `terraform apply` (note: requires manual ADFS update after initial setup).

### Change claims in tokens
Modify the `$claimRules` variable in the `CONFIGURING_OIDC` section of `bootstrap.ps1`. Uses ADFS claim rule language.

### Add more test users
Add to the `PROMOTING_DC` section of `bootstrap.ps1` or create manually via RDP.

### Use a real domain name instead of IP
Set `adfs_federation_name` in tfvars to your DNS name. You'll need to:
1. Point DNS to the Elastic IP after creation
2. Potentially recreate the certificate with the right SAN

## ADFS OIDC Quirks to Know

1. **Audience vs Client ID**: The `aud` claim is the Web API identifier (resource), not the client ID
2. **Scopes**: Must be explicitly granted via `Grant-AdfsApplicationPermission`
3. **Token format**: Access tokens are JWTs but may include non-standard claims
4. **Refresh tokens**: Require specific configuration to work properly
5. **PKCE**: Supported but may need explicit enablement for public clients

## Debugging on the Server

Via RDP, useful commands:
```powershell
# Check setup progress
Get-Content C:\setup-log.txt -Tail 100

# Check ADFS service
Get-Service adfssrv

# View ADFS configuration
Get-AdfsProperties

# View application configuration
Get-AdfsApplicationGroup
Get-AdfsServerApplication
Get-AdfsWebApiApplication

# View claim rules
(Get-AdfsWebApiApplication -Identifier "https://api.aletyx.local").IssuanceTransformRules

# Test token issuance (requires credentials)
# Use browser: https://<IP>/adfs/ls/idpinitiatedsignon.aspx

# ADFS event logs
Get-WinEvent -LogName "AD FS/Admin" -MaxEvents 50
```

## Security Notes

- All passwords auto-generated and stored in SSM Parameter Store
- Self-signed certificate (clients must trust or disable validation)
- Security group allows 0.0.0.0/0 by default - restrict in tfvars
- This is a POC setup, not hardened for production

## Cost Control

- t3.large ~$2/day
- **DESTROY WHEN DONE**: `terraform destroy -auto-approve`
- Everything is in one VPC so destroy cleans up completely
