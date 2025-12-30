#!/bin/bash

# Check if Keycloak is healthy and accessible

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

cd "$PROJECT_DIR/terraform"

DEPLOY_KEYCLOAK=$(terraform output -raw deploy_keycloak 2>/dev/null || echo "false")
KEYCLOAK_URL=$(terraform output -raw keycloak_realm_url 2>/dev/null || echo "")

cd "$PROJECT_DIR"

echo "================================================"
echo "Keycloak Health Check"
echo "================================================"
echo ""

if [ "$DEPLOY_KEYCLOAK" != "true" ]; then
    echo "Keycloak is not deployed as part of this stack."
    echo "Using external IdP configuration."
    exit 0
fi

if [ -z "$KEYCLOAK_URL" ]; then
    echo "ERROR: Could not determine Keycloak URL from Terraform outputs."
    echo "Make sure Terraform has been applied."
    exit 1
fi

echo "Keycloak Realm URL: $KEYCLOAK_URL"
echo ""

# Check OIDC discovery endpoint
echo "Checking OIDC discovery endpoint..."
DISCOVERY_URL="${KEYCLOAK_URL}/.well-known/openid-configuration"
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" "$DISCOVERY_URL")

if [ "$HTTP_CODE" = "200" ]; then
    echo "  OIDC Discovery: OK (HTTP 200)"
else
    echo "  OIDC Discovery: FAILED (HTTP $HTTP_CODE)"
    echo "  Keycloak may still be starting up. Wait a few minutes and try again."
    exit 1
fi

# Check health endpoint
ALB_URL=$(cd "$PROJECT_DIR/terraform" && terraform output -raw alb_url)
HEALTH_URL="${ALB_URL}realms/kie"
echo ""
echo "Checking realm endpoint..."
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" "$HEALTH_URL")

if [ "$HTTP_CODE" = "200" ]; then
    echo "  Realm 'kie': OK (HTTP 200)"
else
    echo "  Realm 'kie': FAILED (HTTP $HTTP_CODE)"
fi

echo ""
echo "================================================"
echo "Keycloak is healthy!"
echo "================================================"
echo ""
echo "Admin Console: ${ALB_URL}admin"
echo "Realm URL: $KEYCLOAK_URL"
echo ""
echo "Test users:"
echo "  jdoe / password"
echo "  alex / password"
echo ""
