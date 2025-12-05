#!/bin/bash

# Build and push Docker image to ECR
# Usage: ./scripts/build-and-push.sh

set -e

echo "================================================"
echo "Building and pushing Docker image to ECR"
echo "================================================"

# Get AWS account ID and region
AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
AWS_REGION=${AWS_REGION:-us-east-1}
PROJECT_NAME=${PROJECT_NAME:-kogito-foureyes}

# ECR repository URL
ECR_REPO="${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/${PROJECT_NAME}"

echo ""
echo "Configuration:"
echo "  AWS Account: ${AWS_ACCOUNT_ID}"
echo "  AWS Region:  ${AWS_REGION}"
echo "  Project:     ${PROJECT_NAME}"
echo "  ECR Repo:    ${ECR_REPO}"
echo ""

# Login to ECR
echo "Logging into ECR..."
aws ecr get-login-password --region ${AWS_REGION} | docker login --username AWS --password-stdin ${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com

# Build Docker image for linux/amd64 (required by ECS Fargate)
echo ""
echo "Building Docker image for linux/amd64..."
docker buildx build --platform linux/amd64 -t ${PROJECT_NAME}:latest --load .

# Tag image for ECR
echo ""
echo "Tagging image for ECR..."
docker tag ${PROJECT_NAME}:latest ${ECR_REPO}:latest
docker tag ${PROJECT_NAME}:latest ${ECR_REPO}:$(git rev-parse --short HEAD 2>/dev/null || echo "manual")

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
