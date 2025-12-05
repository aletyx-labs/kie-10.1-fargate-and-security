#!/bin/bash

# Quick update script - just builds, pushes and redeploys
# Use this after initial deployment when you just need to update the application

set -e

echo "================================================"
echo "Updating ECS service with new image"
echo "================================================"

cd terraform

# Get infrastructure details from Terraform
ECS_CLUSTER=$(terraform output -raw ecs_cluster_name)
ECS_SERVICE=$(terraform output -raw ecs_service_name)
export AWS_REGION=$(terraform output -raw aws_region 2>/dev/null || echo "us-east-1")

cd ..

# Build and push image
echo ""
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
echo "Update initiated successfully!"
echo ""
echo "Monitor deployment:"
echo "  aws ecs describe-services --cluster ${ECS_CLUSTER} --services ${ECS_SERVICE} --region ${AWS_REGION}"
echo ""
echo "View logs:"
echo "  aws logs tail /ecs/kogito-foureyes --follow --region ${AWS_REGION}"
echo "================================================"
