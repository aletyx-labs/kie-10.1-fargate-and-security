#!/bin/bash
set -e

KEYCLOAK_URL="https://keycloak-production-09cc.up.railway.app"
REALM="kogito-app"
ADMIN_USER="aletyxadmin"
ADMIN_PASS="blip-total-download-CLARINET"

echo "================================================"
echo "Setting up Management Console Client"
echo "================================================"
echo ""

# Get admin token
echo "Authenticating as admin..."
ADMIN_TOKEN=$(curl -s -X POST "${KEYCLOAK_URL}/realms/master/protocol/openid-connect/token" \
  -H "Content-Type: application/x-www-form-urlencoded" \
  -d "username=${ADMIN_USER}" \
  -d "password=${ADMIN_PASS}" \
  -d "grant_type=password" \
  -d "client_id=admin-cli" | jq -r '.access_token')

if [ -z "$ADMIN_TOKEN" ] || [ "$ADMIN_TOKEN" = "null" ]; then
  echo "✗ Failed to get admin token"
  exit 1
fi
echo "✓ Admin authenticated"
echo ""

# Create kie-management-console client (public client for management console)
echo "Creating 'kie-management-console' client..."
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" -X POST "${KEYCLOAK_URL}/admin/realms/${REALM}/clients" \
  -H "Authorization: Bearer ${ADMIN_TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{
    "clientId": "kie-management-console",
    "name": "KIE Management Console",
    "description": "Public client for KIE Management Console",
    "enabled": true,
    "protocol": "openid-connect",
    "publicClient": true,
    "standardFlowEnabled": true,
    "implicitFlowEnabled": false,
    "directAccessGrantsEnabled": true,
    "serviceAccountsEnabled": false,
    "authorizationServicesEnabled": false,
    "redirectUris": [
      "http://localhost:8380/*",
      "http://localhost:8380",
      "http://127.0.0.1:8380/*",
      "http://127.0.0.1:8380"
    ],
    "webOrigins": [
      "http://localhost:8380",
      "http://127.0.0.1:8380"
    ],
    "defaultClientScopes": ["openid", "email", "profile", "roles"],
    "optionalClientScopes": ["address", "phone"],
    "attributes": {
      "pkce.code.challenge.method": "S256",
      "post.logout.redirect.uris": "+"
    }
  }')

if [ "$HTTP_CODE" = "201" ]; then
  echo "✓ Client 'kie-management-console' created"
elif [ "$HTTP_CODE" = "409" ]; then
  echo "✓ Client 'kie-management-console' already exists, updating..."

  # Get client UUID
  CLIENT_UUID=$(curl -s "${KEYCLOAK_URL}/admin/realms/${REALM}/clients?clientId=kie-management-console" \
    -H "Authorization: Bearer ${ADMIN_TOKEN}" | jq -r '.[0].id')

  # Update existing client
  curl -s -X PUT "${KEYCLOAK_URL}/admin/realms/${REALM}/clients/${CLIENT_UUID}" \
    -H "Authorization: Bearer ${ADMIN_TOKEN}" \
    -H "Content-Type: application/json" \
    -d '{
      "clientId": "kie-management-console",
      "name": "KIE Management Console",
      "description": "Public client for KIE Management Console",
      "enabled": true,
      "protocol": "openid-connect",
      "publicClient": true,
      "standardFlowEnabled": true,
      "implicitFlowEnabled": false,
      "directAccessGrantsEnabled": true,
      "serviceAccountsEnabled": false,
      "authorizationServicesEnabled": false,
      "redirectUris": [
        "http://localhost:8380/*",
        "http://localhost:8380",
        "http://127.0.0.1:8380/*",
        "http://127.0.0.1:8380"
      ],
      "webOrigins": [
        "http://localhost:8380",
        "http://127.0.0.1:8380"
      ],
      "defaultClientScopes": ["openid", "email", "profile", "roles"],
      "optionalClientScopes": ["address", "phone"],
      "attributes": {
        "pkce.code.challenge.method": "S256",
        "post.logout.redirect.uris": "+"
      }
    }'
  echo "✓ Client updated"
else
  echo "✗ Failed to create client (HTTP $HTTP_CODE)"
fi

echo ""
echo "================================================"
echo "✅ Management Console client configured!"
echo "================================================"
echo ""
echo "Configuration for Management Console:"
echo ""
echo "OpenID Connect Discovery URL:"
echo "  ${KEYCLOAK_URL}/realms/${REALM}/.well-known/openid-configuration"
echo ""
echo "Or use these individual URLs:"
echo "  Issuer URL: ${KEYCLOAK_URL}/realms/${REALM}"
echo "  Authorization Endpoint: ${KEYCLOAK_URL}/realms/${REALM}/protocol/openid-connect/auth"
echo "  Token Endpoint: ${KEYCLOAK_URL}/realms/${REALM}/protocol/openid-connect/token"
echo ""
echo "Client ID: kie-management-console"
echo "Scope: openid email profile"
echo "Audience: (leave empty or use 'kie-app')"
echo ""
echo "Runtime Service URL:"
echo "  http://kogito-foureyes-alb-1522601356.us-east-1.elb.amazonaws.com"
echo ""
