#!/bin/bash

# Build and push Docker image to ECR
# Gets configuration from Terraform outputs

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

echo "================================================"
echo "Building and pushing KIE app image to ECR"
echo "================================================"

# Get configuration from Terraform
cd "$PROJECT_DIR/terraform"

ECR_REPO=$(terraform output -raw ecr_repository_url 2>/dev/null || echo "")
AWS_REGION=$(terraform output -raw aws_region 2>/dev/null || echo "us-east-1")

cd "$PROJECT_DIR"

if [ -z "$ECR_REPO" ]; then
    echo "ERROR: Could not get ECR repository URL from Terraform."
    echo "Please run 'terraform apply' first to create the infrastructure."
    exit 1
fi

AWS_ACCOUNT_ID=$(echo "$ECR_REPO" | cut -d'.' -f1)

echo ""
echo "Configuration:"
echo "  AWS Account: ${AWS_ACCOUNT_ID}"
echo "  AWS Region:  ${AWS_REGION}"
echo "  ECR Repo:    ${ECR_REPO}"
echo ""

# Login to ECR
echo "Logging into ECR..."
aws ecr get-login-password --region ${AWS_REGION} | docker login --username AWS --password-stdin ${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com

# Build Docker image for linux/amd64 (required by ECS Fargate)
echo ""
echo "Building Docker image for linux/amd64..."
docker buildx build --platform linux/amd64 -t kie-app:latest --load .

# Tag image for ECR
echo ""
echo "Tagging image for ECR..."
docker tag kie-app:latest ${ECR_REPO}:latest
docker tag kie-app:latest ${ECR_REPO}:$(git rev-parse --short HEAD 2>/dev/null || echo "manual")

# Push to ECR
echo ""
echo "Pushing image to ECR..."
docker push ${ECR_REPO}:latest
docker push ${ECR_REPO}:$(git rev-parse --short HEAD 2>/dev/null || echo "manual")

echo ""
echo "================================================"
echo "Image successfully pushed to ECR!"
echo "  ${ECR_REPO}:latest"
echo "================================================"
