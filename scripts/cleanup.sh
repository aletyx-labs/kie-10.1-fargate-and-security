#!/bin/bash

# Cleanup script - destroys all AWS resources
# WARNING: This will delete everything including the database!

set -e

echo "================================================"
echo "CLEANUP - This will destroy ALL resources"
echo "================================================"
echo ""
echo "This will delete:"
echo "  - ECS Cluster and Service"
echo "  - Application Load Balancer"
echo "  - RDS PostgreSQL database"
echo "  - ECR repository and all images"
echo "  - VPC and networking components"
echo ""
read -p "Are you ABSOLUTELY sure? (type 'yes' to confirm): " confirm

if [ "$confirm" != "yes" ]; then
    echo "Cleanup cancelled"
    exit 0
fi

cd terraform

# Get ECR repository name for manual cleanup if needed
ECR_REPO=$(terraform output -raw ecr_repository_url 2>/dev/null | cut -d'/' -f2 || echo "")
AWS_REGION=$(terraform output -raw aws_region 2>/dev/null || echo "us-east-1")

# Delete all images from ECR (Terraform can't destroy ECR with images)
if [ ! -z "$ECR_REPO" ]; then
    echo ""
    echo "Deleting ECR images..."
    aws ecr batch-delete-image \
        --repository-name ${ECR_REPO} \
        --image-ids "$(aws ecr list-images --repository-name ${ECR_REPO} --region ${AWS_REGION} --query 'imageIds[*]' --output json)" \
        --region ${AWS_REGION} 2>/dev/null || echo "No images to delete or repository doesn't exist"
fi

# Destroy infrastructure
echo ""
echo "Destroying Terraform infrastructure..."
terraform destroy -auto-approve

echo ""
echo "================================================"
echo "All resources have been destroyed"
echo "================================================"
