#!/bin/bash

KEYCLOAK_URL="https://keycloak-production-09cc.up.railway.app"

# Get admin token
ADMIN_TOKEN=$(curl -s -X POST "${KEYCLOAK_URL}/realms/master/protocol/openid-connect/token" \
  -H "Content-Type: application/x-www-form-urlencoded" \
  -d "username=aletyxadmin" \
  -d "password=blip-total-download-CLARINET" \
  -d "grant_type=password" \
  -d "client_id=admin-cli" | jq -r '.access_token')

echo "Admin Token: ${ADMIN_TOKEN:0:30}..."
echo ""

# Check existing realms
echo "Existing realms:"
curl -s "${KEYCLOAK_URL}/admin/realms" \
  -H "Authorization: Bearer ${ADMIN_TOKEN}" | jq -r '.[].realm'

echo ""

# Check if kie realm exists
echo "Checking for 'kie' realm..."
REALM_EXISTS=$(curl -s "${KEYCLOAK_URL}/admin/realms/kie" \
  -H "Authorization: Bearer ${ADMIN_TOKEN}" \
  -w "\n%{http_code}" | tail -1)

if [ "$REALM_EXISTS" = "200" ]; then
  echo "✓ Realm 'kie' already exists!"
  echo ""
  echo "Checking for clients..."
  curl -s "${KEYCLOAK_URL}/admin/realms/kie/clients?clientId=kie-app" \
    -H "Authorization: Bearer ${ADMIN_TOKEN}" | jq -r '.[].clientId'
else
  echo "✗ Realm 'kie' does not exist (HTTP $REALM_EXISTS)"
fi
