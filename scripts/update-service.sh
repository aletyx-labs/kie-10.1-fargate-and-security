#!/bin/bash

# Quick update script - builds, pushes and redeploys
# Use this after initial deployment when you need to update the application

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

echo "================================================"
echo "Updating ECS services with new images"
echo "================================================"

cd "$PROJECT_DIR/terraform"

# Get infrastructure details from Terraform
ECS_CLUSTER=$(terraform output -raw ecs_cluster_name)
ECS_SERVICE=$(terraform output -raw ecs_service_name)
AWS_REGION=$(terraform output -raw aws_region 2>/dev/null || echo "us-east-1")
DEPLOY_KEYCLOAK=$(terraform output -raw deploy_keycloak 2>/dev/null || echo "false")

cd "$PROJECT_DIR"

# Build and push Keycloak image if deployed
if [ "$DEPLOY_KEYCLOAK" = "true" ]; then
    echo ""
    echo "Building Keycloak image..."
    ./scripts/build-and-push-keycloak.sh

    KEYCLOAK_SERVICE=$(cd terraform && terraform output -raw keycloak_service_name)
fi

# Build and push KIE app image
echo ""
./scripts/build-and-push.sh

# Force new deployments
echo ""
echo "Forcing ECS services to deploy new versions..."

if [ "$DEPLOY_KEYCLOAK" = "true" ]; then
    echo "  Updating Keycloak service..."
    aws ecs update-service \
        --cluster ${ECS_CLUSTER} \
        --service ${KEYCLOAK_SERVICE} \
        --force-new-deployment \
        --region ${AWS_REGION} \
        --no-cli-pager > /dev/null
fi

echo "  Updating KIE app service..."
aws ecs update-service \
    --cluster ${ECS_CLUSTER} \
    --service ${ECS_SERVICE} \
    --force-new-deployment \
    --region ${AWS_REGION} \
    --no-cli-pager > /dev/null

echo ""
echo "================================================"
echo "Update initiated successfully!"
echo "================================================"
echo ""
echo "Monitor deployment:"
echo "  aws ecs describe-services --cluster ${ECS_CLUSTER} --services ${ECS_SERVICE} --region ${AWS_REGION} --query 'services[0].{status:status,running:runningCount}'"
echo ""
echo "View logs:"
echo "  aws logs tail /ecs/${ECS_CLUSTER%-cluster} --follow --region ${AWS_REGION}"
echo ""
