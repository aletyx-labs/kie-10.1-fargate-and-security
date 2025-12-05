#!/bin/bash

# Complete deployment script
# This script will:
# 1. Initialize and apply Terraform
# 2. Build and push Docker image
# 3. Force ECS service to deploy new version

set -e

echo "================================================"
echo "Starting deployment process"
echo "================================================"

# Check if terraform.tfvars exists
if [ ! -f terraform/terraform.tfvars ]; then
    echo "ERROR: terraform/terraform.tfvars not found!"
    echo "Please copy terraform/terraform.tfvars.example to terraform/terraform.tfvars and update the values"
    exit 1
fi

# Navigate to terraform directory
cd terraform

# Initialize Terraform
echo ""
echo "Initializing Terraform..."
terraform init

# Plan
echo ""
echo "Planning Terraform changes..."
terraform plan -out=tfplan

# Apply
echo ""
read -p "Do you want to apply these changes? (yes/no): " confirm
if [ "$confirm" != "yes" ]; then
    echo "Deployment cancelled"
    exit 0
fi

terraform apply tfplan

# Get outputs
echo ""
echo "Getting infrastructure details..."
ECR_URL=$(terraform output -raw ecr_repository_url)
ECS_CLUSTER=$(terraform output -raw ecs_cluster_name)
ECS_SERVICE=$(terraform output -raw ecs_service_name)

# Export for build script
export AWS_REGION=$(terraform output -raw aws_region 2>/dev/null || echo "us-east-1")

cd ..

# Build and push image
echo ""
echo "Building and pushing Docker image..."
./scripts/build-and-push.sh

# Force new deployment
echo ""
echo "Forcing ECS service to deploy new version..."
aws ecs update-service \
    --cluster ${ECS_CLUSTER} \
    --service ${ECS_SERVICE} \
    --force-new-deployment \
    --region ${AWS_REGION}

echo ""
echo "================================================"
echo "Deployment initiated successfully!"
echo ""
echo "It may take a few minutes for the new version to be deployed."
echo ""
echo "Access your application at:"
terraform -chdir=terraform output alb_url
echo ""
echo "Swagger UI:"
terraform -chdir=terraform output swagger_ui_url
echo ""
echo "To check deployment status:"
echo "  aws ecs describe-services --cluster ${ECS_CLUSTER} --services ${ECS_SERVICE} --region ${AWS_REGION}"
echo "================================================"
