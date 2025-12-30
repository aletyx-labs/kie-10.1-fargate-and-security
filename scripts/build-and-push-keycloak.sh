#!/bin/bash

# Build and push Keycloak image with pre-configured realm to ECR
# This script builds a custom Keycloak image that includes the KIE realm configuration

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

echo "================================================"
echo "Building and pushing Keycloak image to ECR"
echo "================================================"

# Get AWS account and region
AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
AWS_REGION=$(cd "$PROJECT_DIR/terraform" && terraform output -raw aws_region 2>/dev/null || echo "us-east-1")

# Check if Keycloak is being deployed
DEPLOY_KEYCLOAK=$(cd "$PROJECT_DIR/terraform" && terraform output -raw deploy_keycloak 2>/dev/null || echo "true")

if [ "$DEPLOY_KEYCLOAK" != "true" ]; then
    echo "Keycloak deployment is disabled (deploy_keycloak = false)"
    echo "Skipping Keycloak image build."
    exit 0
fi

# Get ECR repository URL
ECR_URL=$(cd "$PROJECT_DIR/terraform" && terraform output -raw keycloak_ecr_repository_url 2>/dev/null)

if [ -z "$ECR_URL" ] || [ "$ECR_URL" = "N/A" ]; then
    echo "ERROR: Keycloak ECR repository URL not found."
    echo "Please run 'terraform apply' first to create the infrastructure."
    exit 1
fi

echo "AWS Account: ${AWS_ACCOUNT_ID}"
echo "AWS Region: ${AWS_REGION}"
echo "ECR Repository: ${ECR_URL}"
echo ""

# Login to ECR
echo "Logging in to ECR..."
aws ecr get-login-password --region ${AWS_REGION} | docker login --username AWS --password-stdin ${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com

# Build Keycloak image
echo ""
echo "Building Keycloak image..."
cd "$PROJECT_DIR/keycloak"

# Build for linux/amd64 (required for Fargate)
docker buildx build \
    --platform linux/amd64 \
    -t ${ECR_URL}:latest \
    -t ${ECR_URL}:$(git rev-parse --short HEAD 2>/dev/null || echo "local") \
    --push \
    .

echo ""
echo "================================================"
echo "Keycloak image built and pushed successfully!"
echo "Image: ${ECR_URL}:latest"
echo "================================================"
