variable "aws_region" {
  description = "AWS region to deploy resources"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Project name, used as prefix for all resources"
  type        = string
  default     = "kogito-foureyes"
}

variable "vpc_cidr" {
  description = "CIDR block for VPC"
  type        = string
  default     = "10.0.0.0/16"
}

# Database Configuration
variable "db_name" {
  description = "Database name"
  type        = string
  default     = "kogito"
}

variable "db_username" {
  description = "Database username"
  type        = string
  default     = "kie"
}

variable "db_password" {
  description = "Database password"
  type        = string
  sensitive   = true
  # Set this via environment variable: TF_VAR_db_password
  # Or use terraform.tfvars file (don't commit it!)
}

variable "db_instance_class" {
  description = "RDS instance class (use db.t4g.micro for cheapest option)"
  type        = string
  default     = "db.t4g.micro"
}

# ECS Configuration
variable "task_cpu" {
  description = "CPU units for the task (1 vCPU = 1024)"
  type        = string
  default     = "512"
}

variable "task_memory" {
  description = "Memory for the task in MB"
  type        = string
  default     = "1024"
}

variable "desired_count" {
  description = "Desired number of tasks"
  type        = number
  default     = 1
}

variable "min_capacity" {
  description = "Minimum number of tasks for auto-scaling"
  type        = number
  default     = 1
}

variable "max_capacity" {
  description = "Maximum number of tasks for auto-scaling"
  type        = number
  default     = 4
}

# OIDC/Keycloak Configuration
variable "oidc_secret" {
  description = "OIDC client secret for Keycloak authentication"
  type        = string
  sensitive   = true
  default     = "secret"
}

variable "oidc_client_id" {
  description = "OIDC client ID (only used when deploy_keycloak is false)"
  type        = string
  default     = "kie-app"
}

# Keycloak Deployment Configuration
variable "deploy_keycloak" {
  description = "Whether to deploy Keycloak as part of this stack. Set to false if using external IdP."
  type        = bool
  default     = true
}

variable "keycloak_admin_password" {
  description = "Keycloak admin console password"
  type        = string
  sensitive   = true
  default     = "admin"
}

variable "keycloak_task_cpu" {
  description = "CPU units for Keycloak task (1 vCPU = 1024)"
  type        = string
  default     = "1024"
}

variable "keycloak_task_memory" {
  description = "Memory for Keycloak task in MB"
  type        = string
  default     = "2048"
}

# External OIDC Configuration (when deploy_keycloak = false)
variable "external_oidc_url" {
  description = "External OIDC auth server URL (only used when deploy_keycloak = false)"
  type        = string
  default     = ""
}

# Domain Configuration for ACM Certificates
variable "kie_app_domain" {
  description = "Domain for KIE application (must have ACM certificate)"
  type        = string
  default     = "kie.aletyx.dev"
}

variable "management_console_domain" {
  description = "Domain for Management Console (must have ACM certificate)"
  type        = string
  default     = "console.aletyx.dev"
}

variable "keycloak_domain" {
  description = "Domain for Keycloak (must have ACM certificate, only used when deploy_keycloak=true)"
  type        = string
  default     = "keycloak.aletyx.dev"
}

