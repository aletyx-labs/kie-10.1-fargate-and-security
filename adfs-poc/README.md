# ADFS POC Infrastructure

Disposable ADFS environment for OIDC testing and customer issue replication.

## Purpose

This Terraform module creates a single Windows Server EC2 instance with Active Directory Domain Services and Active Directory Federation Services configured for OIDC authentication. Designed to be spun up quickly, used for testing, and destroyed without leaving anything behind.

## What Gets Created

- Isolated VPC with public subnet
- Windows Server 2022 EC2 instance (t3.large)
- AD DS forest (`poc.local` by default)
- ADFS with OIDC endpoints configured
- Test user account
- Self-signed SSL certificate
- All passwords stored in SSM Parameter Store

## Quick Start

```bash
cd terraform

# Copy and edit the example tfvars
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars with your key pair name and settings

terraform init
terraform apply
```

Setup takes approximately 15 to 20 minutes (Windows is slow). The EC2 instance will reboot once during AD DS promotion.

## After Deployment

1. **Get the outputs:**
   ```bash
   terraform output
   ```

2. **Get admin password for RDP:**
   ```bash
   terraform output -raw get_admin_password_command | bash
   ```

3. **Check setup progress (via RDP):**
   - RDP to the server using the public IP
   - Username: `POC\Administrator`
   - Open PowerShell and run: `Get-Content C:\setup-log.txt -Tail 50`
   - Setup is complete when `C:\ADFS-SETUP-COMPLETE.txt` exists

4. **Get OIDC client secret:**
   - After setup completes, the client secret is in `C:\oidc-client-secret.txt` on the server
   - Or via PowerShell: `Get-Content C:\oidc-client-secret.txt`

## OIDC Configuration for Your App

```properties
# Spring Boot example
spring.security.oauth2.client.registration.adfs.client-id=aletyx-poc-client
spring.security.oauth2.client.registration.adfs.client-secret=<from C:\oidc-client-secret.txt>
spring.security.oauth2.client.registration.adfs.scope=openid,profile,email
spring.security.oauth2.client.registration.adfs.authorization-grant-type=authorization_code
spring.security.oauth2.client.registration.adfs.redirect-uri={baseUrl}/login/oauth2/code/adfs

spring.security.oauth2.client.provider.adfs.issuer-uri=https://<PUBLIC_IP>/adfs
spring.security.oauth2.client.provider.adfs.authorization-uri=https://<PUBLIC_IP>/adfs/oauth2/authorize
spring.security.oauth2.client.provider.adfs.token-uri=https://<PUBLIC_IP>/adfs/oauth2/token
spring.security.oauth2.client.provider.adfs.jwk-set-uri=https://<PUBLIC_IP>/adfs/discovery/keys
spring.security.oauth2.client.provider.adfs.user-info-uri=https://<PUBLIC_IP>/adfs/userinfo
spring.security.oauth2.client.provider.adfs.user-name-attribute=upn
```

## Self-Signed Certificate Handling

The ADFS server uses a self-signed certificate. Options for your client:

### Java (for testing only)
```java
// Disable SSL verification (NEVER in production)
SSLContext sslContext = SSLContext.getInstance("TLS");
sslContext.init(null, new TrustManager[]{new X509TrustManager() {
    public void checkClientTrusted(X509Certificate[] chain, String authType) {}
    public void checkServerTrusted(X509Certificate[] chain, String authType) {}
    public X509Certificate[] getAcceptedIssuers() { return new X509Certificate[0]; }
}}, new SecureRandom());
```

### Import cert to Java truststore
```bash
# Export cert from server (via RDP/PowerShell)
Export-Certificate -Cert (Get-ChildItem Cert:\LocalMachine\My | Where-Object {$_.Subject -like "*adfs*"})[0] -FilePath C:\adfs.cer

# Import to Java truststore
keytool -import -trustcacerts -alias adfspoc -file adfs.cer -keystore $JAVA_HOME/lib/security/cacerts
```

## Test User Credentials

- **Username:** `testuser@poc.local` or `POC\testuser`
- **Password:** Retrieved from SSM (see terraform output)

## Cleanup

```bash
terraform destroy -auto-approve
```

This removes ALL resources including the VPC, so nothing is left behind.

## Common Issues

### Setup stuck or failed
1. RDP to server
2. Check `C:\setup-log.txt` for errors
3. Check setup state: `Get-Content C:\setup-state.txt`
4. You can manually re-run: `C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe -File C:\ProgramData\Amazon\EC2-Windows\Launch\Scripts\bootstrap.ps1`

### ADFS endpoints not responding
1. Check ADFS service: `Get-Service adfssrv`
2. Restart if needed: `Restart-Service adfssrv`
3. Check Windows Firewall rules

### Token validation failures
- ADFS uses RS256 by default
- The `aud` claim is the Web API identifier (resource ID), not the client ID
- ADFS includes extra claims; your app may need to handle them

### Certificate errors
- Self-signed cert must be trusted by client
- Check cert is bound: `netsh http show sslcert`

## Customization

### Adding more redirect URIs
Edit `terraform.tfvars` and re-apply, then update ADFS:

```powershell
# On the server
Set-AdfsServerApplication -TargetIdentifier "aletyx-poc-client" -RedirectUri @(
    "http://localhost:8080/callback",
    "https://newapp.example.com/callback"
)
```

### Adding more test users
```powershell
New-ADUser -Name "Another User" `
    -SamAccountName "anotheruser" `
    -UserPrincipalName "anotheruser@poc.local" `
    -EmailAddress "anotheruser@poc.local" `
    -AccountPassword (ConvertTo-SecureString "P@ssword123!" -AsPlainText -Force) `
    -PasswordNeverExpires $true `
    -Enabled $true
```

### Adding custom claims
```powershell
$newRules = (Get-AdfsWebApiApplication -Identifier "https://api.aletyx.local").IssuanceTransformRules
$newRules += @"

@RuleName = "Custom Claim"
=> issue(Type = "custom_claim", Value = "custom_value");
"@

Set-AdfsWebApiApplication -TargetIdentifier "https://api.aletyx.local" -IssuanceTransformRules $newRules
```

## Cost

- t3.large: ~$0.0832/hour (~$2/day)
- EBS storage: ~$0.10/GB/month
- Elastic IP: Free while attached to running instance
- SSM Parameter Store: Free tier covers this

**Remember to destroy when done!**

---

## Claude Code Notes

This module is designed to be iterable with Claude Code. Key files:

- `main.tf`: Core infrastructure (VPC, EC2, security groups, IAM)
- `variables.tf`: All configurable parameters
- `outputs.tf`: Useful outputs including commands to retrieve secrets
- `scripts/bootstrap.ps1`: PowerShell script that runs on the Windows instance

The bootstrap script uses a state machine pattern to handle reboots during AD DS promotion. States are: INITIAL -> PROMOTING_DC -> INSTALLING_ADFS -> CONFIGURING_OIDC -> FINALIZING -> COMPLETE

If you need to modify the OIDC configuration or add features, the relevant section is in the `CONFIGURING_OIDC` state of the bootstrap script.
