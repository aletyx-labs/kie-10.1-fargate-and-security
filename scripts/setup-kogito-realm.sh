#!/bin/bash
set -e

KEYCLOAK_URL="https://keycloak-production-09cc.up.railway.app"
REALM="kogito-app"
ADMIN_USER="aletyxadmin"
ADMIN_PASS="blip-total-download-CLARINET"

echo "================================================"
echo "Setting up Keycloak (kogito-app realm)"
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

# Create roles
echo "Creating roles..."
for ROLE in managers HR IT admin; do
  HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" -X POST "${KEYCLOAK_URL}/admin/realms/${REALM}/roles" \
    -H "Authorization: Bearer ${ADMIN_TOKEN}" \
    -H "Content-Type: application/json" \
    -d "{\"name\": \"${ROLE}\", \"description\": \"${ROLE} role\"}")

  if [ "$HTTP_CODE" = "201" ]; then
    echo "  ✓ Role '${ROLE}' created"
  elif [ "$HTTP_CODE" = "409" ]; then
    echo "  ✓ Role '${ROLE}' already exists"
  else
    echo "  ✗ Failed to create role '${ROLE}' (HTTP $HTTP_CODE)"
  fi
done
echo ""

# Create kie-app client
echo "Creating 'kie-app' client..."
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" -X POST "${KEYCLOAK_URL}/admin/realms/${REALM}/clients" \
  -H "Authorization: Bearer ${ADMIN_TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{
    "clientId": "kie-app",
    "enabled": true,
    "protocol": "openid-connect",
    "publicClient": false,
    "standardFlowEnabled": true,
    "implicitFlowEnabled": false,
    "directAccessGrantsEnabled": true,
    "serviceAccountsEnabled": true,
    "authorizationServicesEnabled": false,
    "redirectUris": [
      "http://kogito-foureyes-alb-1522601356.us-east-1.elb.amazonaws.com/*",
      "http://localhost:8080/*",
      "http://localhost:8380/*"
    ],
    "webOrigins": ["*"],
    "attributes": {
      "access.token.lifespan": "1800"
    }
  }')

if [ "$HTTP_CODE" = "201" ]; then
  echo "✓ Client 'kie-app' created"
elif [ "$HTTP_CODE" = "409" ]; then
  echo "✓ Client 'kie-app' already exists"
else
  echo "✗ Failed to create client (HTTP $HTTP_CODE)"
fi
echo ""

# Get client secret
echo "Getting client secret..."
CLIENT_UUID=$(curl -s "${KEYCLOAK_URL}/admin/realms/${REALM}/clients?clientId=kie-app" \
  -H "Authorization: Bearer ${ADMIN_TOKEN}" | jq -r '.[0].id')

if [ -n "$CLIENT_UUID" ] && [ "$CLIENT_UUID" != "null" ]; then
  CLIENT_SECRET=$(curl -s "${KEYCLOAK_URL}/admin/realms/${REALM}/clients/${CLIENT_UUID}/client-secret" \
    -H "Authorization: Bearer ${ADMIN_TOKEN}" | jq -r '.value')

  echo "✓ Client secret obtained"
  echo ""
else
  echo "✗ Failed to get client UUID"
  CLIENT_SECRET="secret"
fi

# Create users
echo "Creating users..."

# Create jdoe
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" -X POST "${KEYCLOAK_URL}/admin/realms/${REALM}/users" \
  -H "Authorization: Bearer ${ADMIN_TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{
    "username": "jdoe",
    "enabled": true,
    "email": "jdoe@example.com",
    "firstName": "John",
    "lastName": "Doe",
    "emailVerified": true,
    "credentials": [{
      "type": "password",
      "value": "password",
      "temporary": false
    }]
  }')

if [ "$HTTP_CODE" = "201" ]; then
  echo "  ✓ User 'jdoe' created (password: password)"
elif [ "$HTTP_CODE" = "409" ]; then
  echo "  ✓ User 'jdoe' already exists"
else
  echo "  ✗ Failed to create user 'jdoe' (HTTP $HTTP_CODE)"
fi

# Create alex
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" -X POST "${KEYCLOAK_URL}/admin/realms/${REALM}/users" \
  -H "Authorization: Bearer ${ADMIN_TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{
    "username": "alex",
    "enabled": true,
    "email": "alex@example.com",
    "firstName": "Alex",
    "lastName": "Manager",
    "emailVerified": true,
    "credentials": [{
      "type": "password",
      "value": "password",
      "temporary": false
    }]
  }')

if [ "$HTTP_CODE" = "201" ]; then
  echo "  ✓ User 'alex' created (password: password)"
elif [ "$HTTP_CODE" = "409" ]; then
  echo "  ✓ User 'alex' already exists"
else
  echo "  ✗ Failed to create user 'alex' (HTTP $HTTP_CODE)"
fi
echo ""

# Assign roles to users
echo "Assigning roles to users..."

# Get user IDs
JDOE_ID=$(curl -s "${KEYCLOAK_URL}/admin/realms/${REALM}/users?username=jdoe" \
  -H "Authorization: Bearer ${ADMIN_TOKEN}" | jq -r '.[0].id')

ALEX_ID=$(curl -s "${KEYCLOAK_URL}/admin/realms/${REALM}/users?username=alex" \
  -H "Authorization: Bearer ${ADMIN_TOKEN}" | jq -r '.[0].id')

# Get role representations
MANAGERS_ROLE=$(curl -s "${KEYCLOAK_URL}/admin/realms/${REALM}/roles/managers" \
  -H "Authorization: Bearer ${ADMIN_TOKEN}")
HR_ROLE=$(curl -s "${KEYCLOAK_URL}/admin/realms/${REALM}/roles/HR" \
  -H "Authorization: Bearer ${ADMIN_TOKEN}")
IT_ROLE=$(curl -s "${KEYCLOAK_URL}/admin/realms/${REALM}/roles/IT" \
  -H "Authorization: Bearer ${ADMIN_TOKEN}")

# Assign roles to jdoe
if [ -n "$JDOE_ID" ] && [ "$JDOE_ID" != "null" ]; then
  curl -s -o /dev/null -X POST "${KEYCLOAK_URL}/admin/realms/${REALM}/users/${JDOE_ID}/role-mappings/realm" \
    -H "Authorization: Bearer ${ADMIN_TOKEN}" \
    -H "Content-Type: application/json" \
    -d "[${MANAGERS_ROLE}, ${HR_ROLE}, ${IT_ROLE}]"
  echo "  ✓ Assigned roles to jdoe (managers, HR, IT)"
fi

# Assign roles to alex
if [ -n "$ALEX_ID" ] && [ "$ALEX_ID" != "null" ]; then
  curl -s -o /dev/null -X POST "${KEYCLOAK_URL}/admin/realms/${REALM}/users/${ALEX_ID}/role-mappings/realm" \
    -H "Authorization: Bearer ${ADMIN_TOKEN}" \
    -H "Content-Type: application/json" \
    -d "[${MANAGERS_ROLE}, ${HR_ROLE}, ${IT_ROLE}]"
  echo "  ✓ Assigned roles to alex (managers, HR, IT)"
fi

echo ""
echo "================================================"
echo "✅ Keycloak setup complete!"
echo "================================================"
echo ""
echo "Realm: ${REALM}"
echo "Client ID: kie-app"
echo "Client Secret: ${CLIENT_SECRET}"
echo ""
echo "Users created:"
echo "  - jdoe (password: password) - roles: managers, HR, IT"
echo "  - alex (password: password) - roles: managers, HR, IT"
echo ""
echo "⚠️  IMPORTANT: Update terraform/terraform.tfvars:"
echo "   oidc_secret = \"${CLIENT_SECRET}\""
echo ""
echo "Then deploy:"
echo "   ./scripts/update-service.sh"
echo ""
echo "Test authentication:"
echo "   TOKEN=\$(curl -s -X POST \"${KEYCLOAK_URL}/realms/${REALM}/protocol/openid-connect/token\" \\"
echo "     -d \"client_id=kie-app\" \\"
echo "     -d \"client_secret=${CLIENT_SECRET}\" \\"
echo "     -d \"username=jdoe\" \\"
echo "     -d \"password=password\" \\"
echo "     -d \"grant_type=password\" | jq -r '.access_token')"
echo ""
