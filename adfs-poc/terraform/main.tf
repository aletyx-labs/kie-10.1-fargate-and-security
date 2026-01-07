# ADFS POC Infrastructure
# Disposable ADFS environment for OIDC testing
#
# Usage:
#   terraform init
#   terraform apply -var="key_name=your-keypair"
#   terraform destroy  # nuke it all

terraform {
  required_version = ">= 1.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# Random suffix for unique naming
resource "random_id" "suffix" {
  byte_length = 4
}

locals {
  name_prefix = "adfs-poc-${random_id.suffix.hex}"
  common_tags = {
    Project     = "ADFS-POC"
    Environment = "disposable"
    ManagedBy   = "terraform"
    Purpose     = "OIDC testing"
  }
}

# VPC for isolation (easy to nuke)
resource "aws_vpc" "adfs" {
  cidr_block           = "10.99.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-vpc"
  })
}

resource "aws_internet_gateway" "adfs" {
  vpc_id = aws_vpc.adfs.id

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-igw"
  })
}

resource "aws_subnet" "adfs" {
  vpc_id                  = aws_vpc.adfs.id
  cidr_block              = "10.99.1.0/24"
  availability_zone       = "${var.aws_region}a"
  map_public_ip_on_launch = true

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-subnet"
  })
}

resource "aws_route_table" "adfs" {
  vpc_id = aws_vpc.adfs.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.adfs.id
  }

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-rt"
  })
}

resource "aws_route_table_association" "adfs" {
  subnet_id      = aws_subnet.adfs.id
  route_table_id = aws_route_table.adfs.id
}

# Security Group
resource "aws_security_group" "adfs" {
  name        = "${local.name_prefix}-sg"
  description = "ADFS POC security group"
  vpc_id      = aws_vpc.adfs.id

  # RDP
  ingress {
    description = "RDP"
    from_port   = 3389
    to_port     = 3389
    protocol    = "tcp"
    cidr_blocks = var.allowed_cidrs
  }

  # HTTPS (ADFS)
  ingress {
    description = "HTTPS for ADFS"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = var.allowed_cidrs
  }

  # HTTP (for initial setup/redirect)
  ingress {
    description = "HTTP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = var.allowed_cidrs
  }

  # WinRM for remote PowerShell (optional)
  ingress {
    description = "WinRM HTTPS"
    from_port   = 5986
    to_port     = 5986
    protocol    = "tcp"
    cidr_blocks = var.allowed_cidrs
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-sg"
  })
}

# Get latest Windows Server 2022 AMI
data "aws_ami" "windows_2022" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["Windows_Server-2022-English-Full-Base-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# Generate passwords
resource "random_password" "admin" {
  length           = 16
  special          = true
  override_special = "!@#$%"
}

resource "random_password" "safemode" {
  length           = 16
  special          = true
  override_special = "!@#$%"
}

resource "random_password" "adfs_service" {
  length           = 16
  special          = true
  override_special = "!@#$%"
}

resource "random_password" "test_user" {
  length           = 12
  special          = true
  override_special = "!@#$"
}

# Store passwords in SSM Parameter Store for retrieval
resource "aws_ssm_parameter" "admin_password" {
  name        = "/${local.name_prefix}/admin-password"
  description = "Administrator password for ADFS POC"
  type        = "SecureString"
  value       = random_password.admin.result

  tags = local.common_tags
}

resource "aws_ssm_parameter" "safemode_password" {
  name        = "/${local.name_prefix}/safemode-password"
  description = "Safe mode password for AD DS"
  type        = "SecureString"
  value       = random_password.safemode.result

  tags = local.common_tags
}

resource "aws_ssm_parameter" "adfs_service_password" {
  name        = "/${local.name_prefix}/adfs-service-password"
  description = "ADFS service account password"
  type        = "SecureString"
  value       = random_password.adfs_service.result

  tags = local.common_tags
}

resource "aws_ssm_parameter" "test_user_password" {
  name        = "/${local.name_prefix}/test-user-password"
  description = "Test user password"
  type        = "SecureString"
  value       = random_password.test_user.result

  tags = local.common_tags
}

# IAM role for EC2 to read SSM parameters
resource "aws_iam_role" "adfs" {
  name = "${local.name_prefix}-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
      }
    ]
  })

  tags = local.common_tags
}

resource "aws_iam_role_policy" "adfs_ssm" {
  name = "${local.name_prefix}-ssm-policy"
  role = aws_iam_role.adfs.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "ssm:GetParameter",
          "ssm:GetParameters"
        ]
        Resource = "arn:aws:ssm:${var.aws_region}:*:parameter/${local.name_prefix}/*"
      }
    ]
  })
}

resource "aws_iam_instance_profile" "adfs" {
  name = "${local.name_prefix}-profile"
  role = aws_iam_role.adfs.name
}

# EC2 Instance
resource "aws_instance" "adfs" {
  ami                    = data.aws_ami.windows_2022.id
  instance_type          = var.instance_type
  key_name               = var.key_name
  subnet_id              = aws_subnet.adfs.id
  vpc_security_group_ids = [aws_security_group.adfs.id]
  iam_instance_profile   = aws_iam_instance_profile.adfs.name

  root_block_device {
    volume_size = 100
    volume_type = "gp3"
    encrypted   = true

    tags = merge(local.common_tags, {
      Name = "${local.name_prefix}-root"
    })
  }

  user_data = base64encode(templatefile("${path.module}/scripts/bootstrap.ps1", {
    hostname              = var.adfs_hostname
    domain_name           = var.domain_name
    domain_netbios        = var.domain_netbios
    ssm_prefix            = "/${local.name_prefix}"
    aws_region            = var.aws_region
    adfs_federation_name  = var.adfs_federation_name
    oidc_client_id        = var.oidc_client_id
    oidc_redirect_uris    = join(",", var.oidc_redirect_uris)
    oidc_resource_id      = var.oidc_resource_id
    test_user_upn         = var.test_user_upn
    test_user_email       = var.test_user_email
  }))

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-server"
  })

  # Ignore user_data changes to prevent recreation
  lifecycle {
    ignore_changes = [user_data]
  }
}

# Elastic IP for consistent addressing
resource "aws_eip" "adfs" {
  instance = aws_instance.adfs.id
  domain   = "vpc"

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-eip"
  })
}
