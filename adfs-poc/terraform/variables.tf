variable "aws_region" {
  description = "AWS region to deploy to"
  type        = string
  default     = "us-east-1"
}

variable "key_name" {
  description = "Name of the EC2 key pair for RDP access"
  type        = string
}

variable "instance_type" {
  description = "EC2 instance type (t3.large minimum recommended)"
  type        = string
  default     = "t3.large"
}

variable "allowed_cidrs" {
  description = "CIDR blocks allowed to access ADFS (RDP, HTTPS)"
  type        = list(string)
  default     = ["0.0.0.0/0"]  # Restrict this in production!
}

variable "domain_name" {
  description = "Active Directory domain name"
  type        = string
  default     = "poc.local"
}

variable "domain_netbios" {
  description = "NetBIOS name for the domain"
  type        = string
  default     = "POC"
}

variable "adfs_hostname" {
  description = "ADFS server hostname"
  type        = string
  default     = "YOURPOCADFS"
}

variable "adfs_federation_name" {
  description = "Federation service name (use EIP or DNS name after creation)"
  type        = string
  default     = ""  # Will use public IP if empty
}

# OIDC Application Configuration
variable "oidc_client_id" {
  description = "Client ID for the OIDC application"
  type        = string
  default     = "aletyx-poc-client"
}

variable "oidc_redirect_uris" {
  description = "Redirect URIs for OIDC callbacks"
  type        = list(string)
  default = [
    "http://localhost:8080/callback",
    "http://localhost:8080/oauth2/callback",
    "https://localhost:8443/callback"
  ]
}

variable "oidc_resource_id" {
  description = "Resource identifier (audience) for the OIDC API"
  type        = string
  default     = "https://api.aletyx.local"
}

# Test User Configuration
variable "test_user_upn" {
  description = "Test user UPN"
  type        = string
  default     = "testuser@poc.local"
}

variable "test_user_email" {
  description = "Test user email"
  type        = string
  default     = "testuser@poc.local"
}
