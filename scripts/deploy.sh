#!/bin/bash

# Complete deployment script for KIE Four Eyes application
# This script will:
# 1. Initialize and apply Terraform (creates AWS infrastructure)
# 2. Build and push Keycloak image (if deploy_keycloak = true)
# 3. Build and push KIE application image
# 4. Force ECS services to deploy new versions

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

echo "================================================"
echo "KIE Four Eyes - Full Deployment"
echo "================================================"
echo ""

# Check if terraform.tfvars exists
if [ ! -f "$PROJECT_DIR/terraform/terraform.tfvars" ]; then
    echo "ERROR: terraform/terraform.tfvars not found!"
    echo ""
    echo "Please copy terraform/terraform.tfvars.example to terraform/terraform.tfvars"
    echo "and update the values before running this script."
    echo ""
    echo "  cp terraform/terraform.tfvars.example terraform/terraform.tfvars"
    echo "  # Edit terraform/terraform.tfvars with your configuration"
    echo ""
    exit 1
fi

# Navigate to terraform directory
cd "$PROJECT_DIR/terraform"

# Initialize Terraform
echo "Step 1: Initializing Terraform..."
terraform init

# Plan
echo ""
echo "Step 2: Planning Terraform changes..."
terraform plan -out=tfplan

# Apply
echo ""
read -p "Do you want to apply these changes? (yes/no): " confirm
if [ "$confirm" != "yes" ]; then
    echo "Deployment cancelled"
    exit 0
fi

echo ""
echo "Step 3: Applying Terraform configuration..."
terraform apply tfplan

# Get outputs
echo ""
echo "Step 4: Getting infrastructure details..."
ECR_URL=$(terraform output -raw ecr_repository_url)
ECS_CLUSTER=$(terraform output -raw ecs_cluster_name)
ECS_SERVICE=$(terraform output -raw ecs_service_name)
AWS_REGION=$(terraform output -raw aws_region)
DEPLOY_KEYCLOAK=$(terraform output -raw deploy_keycloak)

cd "$PROJECT_DIR"

# Build and push Keycloak image if enabled
if [ "$DEPLOY_KEYCLOAK" = "true" ]; then
    echo ""
    echo "Step 5a: Building and pushing Keycloak image..."
    ./scripts/build-and-push-keycloak.sh

    # Get Keycloak service name
    KEYCLOAK_SERVICE=$(cd terraform && terraform output -raw keycloak_service_name)
fi

# Build and push KIE application image
echo ""
echo "Step 5b: Building and pushing KIE application image..."
./scripts/build-and-push.sh

# Force new deployments
echo ""
echo "Step 6: Forcing ECS services to deploy new versions..."

if [ "$DEPLOY_KEYCLOAK" = "true" ]; then
    echo "  - Updating Keycloak service..."
    aws ecs update-service \
        --cluster ${ECS_CLUSTER} \
        --service ${KEYCLOAK_SERVICE} \
        --force-new-deployment \
        --region ${AWS_REGION} \
        --no-cli-pager > /dev/null
fi

echo "  - Updating KIE application service..."
aws ecs update-service \
    --cluster ${ECS_CLUSTER} \
    --service ${ECS_SERVICE} \
    --force-new-deployment \
    --region ${AWS_REGION} \
    --no-cli-pager > /dev/null

# Print summary
echo ""
echo "================================================"
echo "Deployment initiated successfully!"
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

if [ "$DEPLOY_KEYCLOAK" = "true" ]; then
    echo "Keycloak URLs:"
    echo "  Admin Console:    $(terraform output -raw keycloak_url)"
    echo "  OIDC Realm URL:   $(terraform output -raw keycloak_realm_url)"
    echo ""
    echo "Keycloak Admin Credentials:"
    echo "  Username: admin"
    echo "  Password: (configured in terraform.tfvars)"
    echo ""
    echo "Test Users:"
    echo "  jdoe / password  (roles: managers, IT, HR)"
    echo "  alex / password  (roles: managers, IT, HR)"
    echo ""
fi

echo "To monitor deployment status:"
echo "  aws ecs describe-services --cluster ${ECS_CLUSTER} --services ${ECS_SERVICE} --region ${AWS_REGION} --query 'services[0].{status:status,running:runningCount,desired:desiredCount}'"
echo ""
echo "To view logs:"
echo "  aws logs tail /ecs/$(terraform output -raw cloudwatch_log_group | sed 's|/ecs/||') --follow --region ${AWS_REGION}"
echo "================================================"
