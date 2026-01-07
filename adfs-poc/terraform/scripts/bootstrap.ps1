<powershell>
# ADFS POC Bootstrap Script
# This script runs on first boot and sets up AD DS + ADFS
# Progress is logged to C:\setup-log.txt

$ErrorActionPreference = "Continue"
$LogFile = "C:\setup-log.txt"

function Write-Log {
    param([string]$Message)
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    "$timestamp - $Message" | Out-File -FilePath $LogFile -Append
    Write-Host $Message
}

function Get-SSMParameter {
    param([string]$Name)
    try {
        $result = aws ssm get-parameter --name $Name --with-decryption --query 'Parameter.Value' --output text --region "${aws_region}"
        return $result
    } catch {
        Write-Log "Failed to get SSM parameter $Name : $_"
        return $null
    }
}

Write-Log "=========================================="
Write-Log "ADFS POC Setup Starting"
Write-Log "=========================================="

# Variables from Terraform
$Hostname = "${hostname}"
$DomainName = "${domain_name}"
$DomainNetBios = "${domain_netbios}"
$SSMPrefix = "${ssm_prefix}"
$AWSRegion = "${aws_region}"
$ADFSFederationName = "${adfs_federation_name}"
$OIDCClientId = "${oidc_client_id}"
$OIDCRedirectUris = "${oidc_redirect_uris}".Split(",")
$OIDCResourceId = "${oidc_resource_id}"
$TestUserUPN = "${test_user_upn}"
$TestUserEmail = "${test_user_email}"

# State file to track progress across reboots
$StateFile = "C:\setup-state.txt"

function Get-SetupState {
    if (Test-Path $StateFile) {
        return Get-Content $StateFile
    }
    return "INITIAL"
}

function Set-SetupState {
    param([string]$State)
    $State | Out-File -FilePath $StateFile -Force
    Write-Log "State changed to: $State"
}

$currentState = Get-SetupState
Write-Log "Current setup state: $currentState"

switch ($currentState) {
    "INITIAL" {
        Write-Log "Phase 1: Initial Setup"
        
        # Set hostname
        Write-Log "Setting hostname to $Hostname"
        Rename-Computer -NewName $Hostname -Force
        
        # Install AWS CLI if not present
        if (-not (Get-Command aws -ErrorAction SilentlyContinue)) {
            Write-Log "Installing AWS CLI..."
            $installerUrl = "https://awscli.amazonaws.com/AWSCLIV2.msi"
            $installerPath = "C:\AWSCLIV2.msi"
            Invoke-WebRequest -Uri $installerUrl -OutFile $installerPath
            Start-Process msiexec.exe -Wait -ArgumentList "/i $installerPath /quiet"
            $env:Path = [System.Environment]::GetEnvironmentVariable("Path","Machine")
        }
        
        # Install AD DS role
        Write-Log "Installing AD-Domain-Services role..."
        Install-WindowsFeature AD-Domain-Services -IncludeManagementTools
        
        # Get passwords from SSM
        Write-Log "Retrieving passwords from SSM..."
        $SafeModePass = Get-SSMParameter -Name "$SSMPrefix/safemode-password"
        
        if (-not $SafeModePass) {
            Write-Log "ERROR: Could not retrieve safemode password from SSM"
            Set-SetupState "ERROR"
            exit 1
        }
        
        $SafeModeSecure = ConvertTo-SecureString $SafeModePass -AsPlainText -Force
        
        # Promote to Domain Controller
        Write-Log "Promoting to Domain Controller..."
        Write-Log "Domain: $DomainName, NetBIOS: $DomainNetBios"
        
        Set-SetupState "PROMOTING_DC"
        
        Install-ADDSForest `
            -DomainName $DomainName `
            -DomainNetbiosName $DomainNetBios `
            -SafeModeAdministratorPassword $SafeModeSecure `
            -InstallDns `
            -NoRebootOnCompletion:$false `
            -Force
        
        # Server will reboot automatically
    }
    
    "PROMOTING_DC" {
        Write-Log "Phase 2: Post DC Promotion (waiting for AD DS to be ready)"
        
        # Wait for AD DS to be fully operational
        $maxAttempts = 30
        $attempt = 0
        while ($attempt -lt $maxAttempts) {
            try {
                Get-ADDomain -ErrorAction Stop | Out-Null
                Write-Log "AD DS is ready"
                break
            } catch {
                Write-Log "Waiting for AD DS... (attempt $attempt of $maxAttempts)"
                Start-Sleep -Seconds 30
                $attempt++
            }
        }
        
        if ($attempt -eq $maxAttempts) {
            Write-Log "ERROR: AD DS did not become ready in time"
            Set-SetupState "ERROR"
            exit 1
        }
        
        # Get passwords from SSM
        $ADFSServicePass = Get-SSMParameter -Name "$SSMPrefix/adfs-service-password"
        $TestUserPass = Get-SSMParameter -Name "$SSMPrefix/test-user-password"
        
        # Create ADFS service account
        Write-Log "Creating ADFS service account..."
        $ADFSServiceSecure = ConvertTo-SecureString $ADFSServicePass -AsPlainText -Force
        
        New-ADUser -Name "svc_adfs" `
            -SamAccountName "svc_adfs" `
            -UserPrincipalName "svc_adfs@$DomainName" `
            -AccountPassword $ADFSServiceSecure `
            -PasswordNeverExpires $true `
            -CannotChangePassword $true `
            -Enabled $true
        
        # Create test user
        Write-Log "Creating test user..."
        $TestUserSecure = ConvertTo-SecureString $TestUserPass -AsPlainText -Force
        $TestUserSam = $TestUserUPN.Split("@")[0]
        
        New-ADUser -Name "Test User" `
            -SamAccountName $TestUserSam `
            -UserPrincipalName $TestUserUPN `
            -EmailAddress $TestUserEmail `
            -GivenName "Test" `
            -Surname "User" `
            -AccountPassword $TestUserSecure `
            -PasswordNeverExpires $true `
            -Enabled $true
        
        Write-Log "AD users created successfully"
        Set-SetupState "INSTALLING_ADFS"
        
        # Continue to ADFS installation
        & $MyInvocation.MyCommand.Path
    }
    
    "INSTALLING_ADFS" {
        Write-Log "Phase 3: Installing ADFS"
        
        # Get the public IP for federation service name
        $PublicIP = (Invoke-RestMethod -Uri "http://169.254.169.254/latest/meta-data/public-ipv4")
        Write-Log "Public IP: $PublicIP"
        
        # Use provided federation name or fall back to IP
        if ([string]::IsNullOrEmpty($ADFSFederationName)) {
            $FederationServiceName = $PublicIP
        } else {
            $FederationServiceName = $ADFSFederationName
        }
        Write-Log "Federation Service Name: $FederationServiceName"
        
        # Install ADFS role
        Write-Log "Installing ADFS-Federation role..."
        Install-WindowsFeature ADFS-Federation -IncludeManagementTools
        
        # Create self-signed certificate
        Write-Log "Creating self-signed certificate..."
        $cert = New-SelfSignedCertificate `
            -DnsName $FederationServiceName, "localhost", $PublicIP, "enterpriseregistration.$DomainName" `
            -CertStoreLocation cert:\LocalMachine\My `
            -KeyExportPolicy Exportable `
            -KeySpec KeyExchange `
            -KeyLength 2048 `
            -KeyAlgorithm RSA `
            -HashAlgorithm SHA256 `
            -NotAfter (Get-Date).AddYears(2) `
            -Provider "Microsoft Enhanced RSA and AES Cryptographic Provider"
        
        Write-Log "Certificate thumbprint: $($cert.Thumbprint)"
        
        # Save cert thumbprint for later reference
        $cert.Thumbprint | Out-File -FilePath "C:\adfs-cert-thumbprint.txt" -Force
        
        # Get ADFS service password
        $ADFSServicePass = Get-SSMParameter -Name "$SSMPrefix/adfs-service-password"
        $ADFSServiceSecure = ConvertTo-SecureString $ADFSServicePass -AsPlainText -Force
        $ADFSCred = New-Object System.Management.Automation.PSCredential("$DomainNetBios\svc_adfs", $ADFSServiceSecure)
        
        # Configure ADFS farm
        Write-Log "Configuring ADFS farm..."
        
        try {
            Install-AdfsFarm `
                -CertificateThumbprint $cert.Thumbprint `
                -FederationServiceName $FederationServiceName `
                -FederationServiceDisplayName "POC ADFS Server" `
                -ServiceAccountCredential $ADFSCred `
                -OverwriteConfiguration
            
            Write-Log "ADFS farm configured successfully"
        } catch {
            Write-Log "ERROR configuring ADFS farm: $_"
            Set-SetupState "ERROR"
            exit 1
        }
        
        Set-SetupState "CONFIGURING_OIDC"
        
        # Need to restart ADFS service before configuring applications
        Write-Log "Restarting ADFS service..."
        Restart-Service adfssrv
        Start-Sleep -Seconds 30
        
        # Continue to OIDC configuration
        & $MyInvocation.MyCommand.Path
    }
    
    "CONFIGURING_OIDC" {
        Write-Log "Phase 4: Configuring OIDC Application"
        
        # Wait for ADFS service to be ready
        $maxAttempts = 10
        $attempt = 0
        while ($attempt -lt $maxAttempts) {
            $svc = Get-Service adfssrv -ErrorAction SilentlyContinue
            if ($svc.Status -eq "Running") {
                Write-Log "ADFS service is running"
                break
            }
            Write-Log "Waiting for ADFS service... (attempt $attempt)"
            Start-Sleep -Seconds 15
            $attempt++
        }
        
        # Create Application Group
        Write-Log "Creating OIDC Application Group..."
        $AppGroupId = "poc-app-group"
        
        try {
            # Remove existing if present (idempotency)
            $existing = Get-AdfsApplicationGroup -ApplicationGroupIdentifier $AppGroupId -ErrorAction SilentlyContinue
            if ($existing) {
                Write-Log "Removing existing application group..."
                Remove-AdfsApplicationGroup -TargetApplicationGroupIdentifier $AppGroupId -Confirm:$false
            }
            
            New-AdfsApplicationGroup -Name "POC Application" -ApplicationGroupIdentifier $AppGroupId
            Write-Log "Application group created"
        } catch {
            Write-Log "ERROR creating application group: $_"
        }
        
        # Add Server Application (confidential client)
        Write-Log "Adding OIDC Server Application..."
        try {
            $serverApp = Add-AdfsServerApplication `
                -Name "POC Client Application" `
                -ApplicationGroupIdentifier $AppGroupId `
                -Identifier $OIDCClientId `
                -RedirectUri $OIDCRedirectUris `
                -GenerateClientSecret
            
            # Save client secret
            $clientSecret = $serverApp.ClientSecret
            $clientSecret | Out-File -FilePath "C:\oidc-client-secret.txt" -Force
            Write-Log "Client secret saved to C:\oidc-client-secret.txt"
            Write-Log "Client ID: $OIDCClientId"
        } catch {
            Write-Log "ERROR adding server application: $_"
        }
        
        # Add Web API Application (the resource)
        Write-Log "Adding OIDC Web API Application..."
        try {
            Add-AdfsWebApiApplication `
                -Name "POC API Resource" `
                -ApplicationGroupIdentifier $AppGroupId `
                -Identifier $OIDCResourceId `
                -AccessControlPolicyName "Permit everyone"
            
            Write-Log "Web API application added"
        } catch {
            Write-Log "ERROR adding web API application: $_"
        }
        
        # Configure claim rules
        Write-Log "Configuring claim rules..."
        $claimRules = @"
@RuleTemplate = "LdapClaims"
@RuleName = "AD User Claims"
c:[Type == "http://schemas.microsoft.com/ws/2008/06/identity/claims/windowsaccountname", Issuer == "AD AUTHORITY"]
 => issue(store = "Active Directory", 
    types = ("http://schemas.xmlsoap.org/ws/2005/05/identity/claims/upn", 
             "http://schemas.xmlsoap.org/ws/2005/05/identity/claims/emailaddress", 
             "http://schemas.xmlsoap.org/ws/2005/05/identity/claims/givenname", 
             "http://schemas.xmlsoap.org/ws/2005/05/identity/claims/surname",
             "http://schemas.xmlsoap.org/ws/2005/05/identity/claims/name"), 
    query = ";userPrincipalName,mail,givenName,sn,displayName;{0}", 
    param = c.Value);

@RuleTemplate = "PassThroughClaims"  
@RuleName = "Pass Through UPN as sub"
c:[Type == "http://schemas.xmlsoap.org/ws/2005/05/identity/claims/upn"]
 => issue(Type = "sub", Issuer = c.Issuer, OriginalIssuer = c.OriginalIssuer, Value = c.Value, ValueType = c.ValueType);
"@
        
        try {
            Set-AdfsWebApiApplication `
                -TargetIdentifier $OIDCResourceId `
                -IssuanceTransformRules $claimRules
            
            Write-Log "Claim rules configured"
        } catch {
            Write-Log "ERROR setting claim rules: $_"
        }
        
        # Grant permissions
        Write-Log "Granting application permissions..."
        try {
            Grant-AdfsApplicationPermission `
                -ClientRoleIdentifier $OIDCClientId `
                -ServerRoleIdentifier $OIDCResourceId `
                -ScopeNames "openid", "profile", "email", "allatclaims"
            
            Write-Log "Permissions granted"
        } catch {
            Write-Log "ERROR granting permissions: $_"
        }
        
        Set-SetupState "FINALIZING"
        & $MyInvocation.MyCommand.Path
    }
    
    "FINALIZING" {
        Write-Log "Phase 5: Finalizing Setup"
        
        # Get public IP
        $PublicIP = (Invoke-RestMethod -Uri "http://169.254.169.254/latest/meta-data/public-ipv4")
        
        # Enable required ADFS endpoints
        Write-Log "Enabling ADFS endpoints..."
        try {
            # Enable OAuth2 endpoints
            Set-AdfsEndpoint -TargetAddressPath "/adfs/oauth2/" -Proxy $true
            Enable-AdfsEndpoint -TargetAddressPath "/adfs/oauth2/"
            
            # Enable UserInfo endpoint  
            Set-AdfsEndpoint -TargetAddressPath "/adfs/userinfo" -Proxy $true
            
            Write-Log "Endpoints enabled"
        } catch {
            Write-Log "Note: Some endpoints may already be enabled: $_"
        }
        
        # Configure ADFS for better OIDC compatibility
        Write-Log "Configuring ADFS properties..."
        try {
            Set-AdfsProperties -EnableIdPInitiatedSignonPage $true
            Write-Log "IdP-initiated signon page enabled"
        } catch {
            Write-Log "Note: $_"
        }
        
        # Create summary file
        $summary = @"
========================================
ADFS POC Setup Complete
========================================

Public IP: $PublicIP

OIDC Endpoints:
  Discovery:  https://$PublicIP/adfs/.well-known/openid-configuration
  Authorize:  https://$PublicIP/adfs/oauth2/authorize
  Token:      https://$PublicIP/adfs/oauth2/token
  UserInfo:   https://$PublicIP/adfs/userinfo
  JWKS:       https://$PublicIP/adfs/discovery/keys

Client Configuration:
  Client ID:     $OIDCClientId
  Client Secret: (see C:\oidc-client-secret.txt)
  Resource ID:   $OIDCResourceId
  Redirect URIs: $($OIDCRedirectUris -join ", ")

Test User:
  Username: $TestUserUPN
  Password: (retrieve from SSM: $SSMPrefix/test-user-password)

ADFS Management:
  Open Server Manager > Tools > AD FS Management

Certificate:
  Thumbprint: $(Get-Content C:\adfs-cert-thumbprint.txt -ErrorAction SilentlyContinue)
  Note: Self-signed cert, clients need to trust it or disable cert validation

Troubleshooting:
  Check ADFS event logs: Event Viewer > Applications and Services Logs > AD FS
  Test IdP page: https://$PublicIP/adfs/ls/idpinitiatedsignon.aspx

========================================
"@
        
        $summary | Out-File -FilePath "C:\ADFS-SETUP-COMPLETE.txt" -Force
        Write-Log $summary
        
        Set-SetupState "COMPLETE"
        Write-Log "=========================================="
        Write-Log "SETUP COMPLETE!"
        Write-Log "=========================================="
    }
    
    "COMPLETE" {
        Write-Log "Setup already complete. Nothing to do."
    }
    
    "ERROR" {
        Write-Log "Setup is in ERROR state. Check logs and fix manually."
    }
}
</powershell>
<persist>true</persist>
