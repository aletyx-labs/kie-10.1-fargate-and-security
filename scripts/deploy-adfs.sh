#!/bin/bash

# ADFS Parallel Deployment Script
# This script deploys a second instance of KIE Four Eyes using ADFS for authentication

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

echo "================================================"
echo "KIE Four Eyes - ADFS Parallel Deployment"
echo "================================================"
echo ""

# Check if terraform-adfs.tfvars exists
if [ ! -f "$PROJECT_DIR/terraform/terraform-adfs.tfvars" ]; then
    echo "ERROR: terraform/terraform-adfs.tfvars not found!"
    echo ""
    echo "Please copy terraform/terraform-adfs.tfvars.example to terraform/terraform-adfs.tfvars"
    echo "and update the values before running this script."
    echo ""
    echo "  cp terraform/terraform-adfs.tfvars.example terraform/terraform-adfs.tfvars"
    echo "  # Edit terraform/terraform-adfs.tfvars with your ADFS configuration"
    echo ""
    exit 1
fi

# Navigate to terraform directory
cd "$PROJECT_DIR/terraform"

# Check if ADFS workspace exists, create if not
if ! terraform workspace list | grep -q "adfs"; then
    echo "Creating Terraform workspace 'adfs'..."
    terraform workspace new adfs
else
    echo "Switching to Terraform workspace 'adfs'..."
    terraform workspace select adfs
fi

# Initialize Terraform
echo ""
echo "Step 1: Initializing Terraform..."
terraform init

# Plan
echo ""
echo "Step 2: Planning Terraform changes..."
terraform plan -var-file="terraform-adfs.tfvars" -out=tfplan-adfs

# Apply
echo ""
read -p "Do you want to apply these changes? (yes/no): " confirm
if [ "$confirm" != "yes" ]; then
    echo "Deployment cancelled"
    exit 0
fi

echo ""
echo "Step 3: Applying Terraform configuration..."
terraform apply tfplan-adfs

# Get outputs
echo ""
echo "Step 4: Getting infrastructure details..."
ECR_URL=$(terraform output -raw ecr_repository_url)
ECS_CLUSTER=$(terraform output -raw ecs_cluster_name)
ECS_SERVICE=$(terraform output -raw ecs_service_name)
AWS_REGION=$(terraform output -raw aws_region)

cd "$PROJECT_DIR"

# Build and push KIE application image with ADFS tag
echo ""
echo "Step 5: Building and pushing KIE application image..."

# Login to ECR
echo "Logging into ECR..."
aws ecr get-login-password --region $AWS_REGION | docker login --username AWS --password-stdin $ECR_URL

# Build Docker image
echo "Building Docker image for linux/amd64..."
docker buildx build --platform linux/amd64 -t ${ECR_URL}:adfs-latest .

# Tag for ECR
echo "Tagging image for ECR..."
docker tag ${ECR_URL}:adfs-latest ${ECR_URL}:adfs-$(git rev-parse --short HEAD 2>/dev/null || echo "latest")

# Push to ECR
echo "Pushing image to ECR..."
docker push ${ECR_URL}:adfs-latest
docker push ${ECR_URL}:adfs-$(git rev-parse --short HEAD 2>/dev/null || echo "latest")

# Force new deployment
echo ""
echo "Step 6: Forcing ECS service to deploy new version..."
aws ecs update-service \
    --cluster ${ECS_CLUSTER} \
    --service ${ECS_SERVICE} \
    --force-new-deployment \
    --region ${AWS_REGION} \
    --no-cli-pager > /dev/null

# Print summary
echo ""
echo "================================================"
echo "ADFS Deployment initiated successfully!"
echo "================================================"
echo ""
echo "It may take 3-5 minutes for services to become healthy."
echo ""

cd "$PROJECT_DIR/terraform"
echo "Application URLs:"
echo "  Main Application: $(terraform output -raw alb_url)"
echo "  Swagger UI:       $(terraform output -raw swagger_ui_url)"
echo "  GraphQL UI:       $(terraform output -raw graphql_ui_url)"
echo "  Health Check:     $(terraform output -raw health_check_url)"
echo ""

echo "ADFS Configuration:"
echo "  OIDC URL: $(terraform output -raw keycloak_realm_url 2>/dev/null || echo 'See terraform-adfs.tfvars')"
echo ""

echo "To monitor deployment status:"
echo "  aws ecs describe-services --cluster ${ECS_CLUSTER} --services ${ECS_SERVICE} --region ${AWS_REGION} --query 'services[0].{status:status,running:runningCount,desired:desiredCount}'"
echo ""
echo "To view logs:"
echo "  aws logs tail /ecs/$(terraform output -raw cloudwatch_log_group | sed 's|/ecs/||') --follow --region ${AWS_REGION}"
echo ""
echo "To compare with Keycloak deployment:"
echo "  terraform workspace select default"
echo "  terraform output"
echo "================================================"
