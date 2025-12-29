#!/bin/bash

# Cleanup script - destroys all AWS resources
# WARNING: This will delete everything including the database!

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

echo "================================================"
echo "CLEANUP - This will destroy ALL resources"
echo "================================================"
echo ""
echo "This will delete:"
echo "  - ECS Cluster and all Services"
echo "  - Keycloak (if deployed)"
echo "  - Application Load Balancer"
echo "  - RDS PostgreSQL database (ALL DATA WILL BE LOST)"
echo "  - ECR repositories and all images"
echo "  - VPC and networking components"
echo ""
read -p "Are you ABSOLUTELY sure? (type 'yes' to confirm): " confirm

if [ "$confirm" != "yes" ]; then
    echo "Cleanup cancelled"
    exit 0
fi

cd "$PROJECT_DIR/terraform"

# Get repository names and region
AWS_REGION=$(terraform output -raw aws_region 2>/dev/null || echo "us-east-1")
ECR_REPO=$(terraform output -raw ecr_repository_url 2>/dev/null | cut -d'/' -f2 || echo "")
DEPLOY_KEYCLOAK=$(terraform output -raw deploy_keycloak 2>/dev/null || echo "false")
KEYCLOAK_ECR_REPO=""

if [ "$DEPLOY_KEYCLOAK" = "true" ]; then
    KEYCLOAK_ECR_REPO=$(terraform output -raw keycloak_ecr_repository_url 2>/dev/null | cut -d'/' -f2 || echo "")
fi

# Delete all images from KIE app ECR repository
if [ ! -z "$ECR_REPO" ]; then
    echo ""
    echo "Deleting KIE app ECR images..."
    IMAGES=$(aws ecr list-images --repository-name ${ECR_REPO} --region ${AWS_REGION} --query 'imageIds[*]' --output json 2>/dev/null || echo "[]")
    if [ "$IMAGES" != "[]" ]; then
        aws ecr batch-delete-image \
            --repository-name ${ECR_REPO} \
            --image-ids "${IMAGES}" \
            --region ${AWS_REGION} 2>/dev/null || echo "Failed to delete images or repository doesn't exist"
    else
        echo "No images to delete"
    fi
fi

# Delete all images from Keycloak ECR repository
if [ ! -z "$KEYCLOAK_ECR_REPO" ] && [ "$KEYCLOAK_ECR_REPO" != "N/A" ]; then
    echo ""
    echo "Deleting Keycloak ECR images..."
    IMAGES=$(aws ecr list-images --repository-name ${KEYCLOAK_ECR_REPO} --region ${AWS_REGION} --query 'imageIds[*]' --output json 2>/dev/null || echo "[]")
    if [ "$IMAGES" != "[]" ]; then
        aws ecr batch-delete-image \
            --repository-name ${KEYCLOAK_ECR_REPO} \
            --image-ids "${IMAGES}" \
            --region ${AWS_REGION} 2>/dev/null || echo "Failed to delete images or repository doesn't exist"
    else
        echo "No images to delete"
    fi
fi

# Destroy infrastructure
echo ""
echo "Destroying Terraform infrastructure..."
terraform destroy -auto-approve

echo ""
echo "================================================"
echo "All resources have been destroyed"
echo "================================================"
