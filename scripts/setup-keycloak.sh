#!/bin/bash
set -e

KEYCLOAK_URL="https://keycloak-production-09cc.up.railway.app"
ADMIN_USER="aletyxadmin"
ADMIN_PASS="blip-total-download-CLARINET"

echo "================================================"
echo "Setting up Keycloak Realm for Four Eyes App"
echo "================================================"
echo ""

# Step 1: Get admin token
echo "Step 1: Authenticating as admin..."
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

# Step 2: Create kie realm
echo ""
echo "Step 2: Creating 'kie' realm..."
CREATE_REALM=$(curl -s -w "\n%{http_code}" -X POST "${KEYCLOAK_URL}/admin/realms" \
  -H "Authorization: Bearer ${ADMIN_TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{
    "realm": "kie",
    "enabled": true,
    "displayName": "KIE Realm",
    "sslRequired": "none",
    "registrationAllowed": false,
    "loginWithEmailAllowed": true,
    "duplicateEmailsAllowed": false,
    "resetPasswordAllowed": true,
    "editUsernameAllowed": false,
    "bruteForceProtected": true
  }')

HTTP_CODE=$(echo "$CREATE_REALM" | tail -n1)
if [ "$HTTP_CODE" = "201" ] || [ "$HTTP_CODE" = "409" ]; then
  echo "✓ Realm 'kie' created (or already exists)"
else
  echo "✗ Failed to create realm (HTTP $HTTP_CODE)"
  echo "$CREATE_REALM" | head -n-1
fi

# Step 3: Create roles
echo ""
echo "Step 3: Creating roles..."
for ROLE in managers HR IT admin; do
  CREATE_ROLE=$(curl -s -w "\n%{http_code}" -X POST "${KEYCLOAK_URL}/admin/realms/kie/roles" \
    -H "Authorization: Bearer ${ADMIN_TOKEN}" \
    -H "Content-Type: application/json" \
    -d "{\"name\": \"${ROLE}\", \"description\": \"${ROLE} role\"}")

  HTTP_CODE=$(echo "$CREATE_ROLE" | tail -n1)
  if [ "$HTTP_CODE" = "201" ] || [ "$HTTP_CODE" = "409" ]; then
    echo "  ✓ Role '${ROLE}' created"
  else
    echo "  ✗ Failed to create role '${ROLE}' (HTTP $HTTP_CODE)"
  fi
done

# Step 4: Create kie-app client
echo ""
echo "Step 4: Creating 'kie-app' client..."
CREATE_CLIENT=$(curl -s -w "\n%{http_code}" -X POST "${KEYCLOAK_URL}/admin/realms/kie/clients" \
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

HTTP_CODE=$(echo "$CREATE_CLIENT" | tail -n1)
if [ "$HTTP_CODE" = "201" ] || [ "$HTTP_CODE" = "409" ]; then
  echo "✓ Client 'kie-app' created"
else
  echo "✗ Failed to create client (HTTP $HTTP_CODE)"
  echo "$CREATE_CLIENT" | head -n-1
fi

# Step 5: Get client secret
echo ""
echo "Step 5: Getting client secret..."
CLIENT_UUID=$(curl -s "${KEYCLOAK_URL}/admin/realms/kie/clients?clientId=kie-app" \
  -H "Authorization: Bearer ${ADMIN_TOKEN}" | jq -r '.[0].id')

if [ -n "$CLIENT_UUID" ] && [ "$CLIENT_UUID" != "null" ]; then
  CLIENT_SECRET=$(curl -s "${KEYCLOAK_URL}/admin/realms/kie/clients/${CLIENT_UUID}/client-secret" \
    -H "Authorization: Bearer ${ADMIN_TOKEN}" | jq -r '.value')

  echo "✓ Client secret: ${CLIENT_SECRET}"
  echo ""
  echo "⚠️  IMPORTANT: Save this secret for your terraform.tfvars:"
  echo "   oidc_secret = \"${CLIENT_SECRET}\""
  echo ""
else
  echo "✗ Failed to get client UUID"
fi

# Step 6: Create users
echo ""
echo "Step 6: Creating users..."

# Create jdoe
echo "  Creating user 'jdoe'..."
CREATE_JDOE=$(curl -s -w "\n%{http_code}" -X POST "${KEYCLOAK_URL}/admin/realms/kie/users" \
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

HTTP_CODE=$(echo "$CREATE_JDOE" | tail -n1)
if [ "$HTTP_CODE" = "201" ] || [ "$HTTP_CODE" = "409" ]; then
  echo "  ✓ User 'jdoe' created (password: password)"
else
  echo "  ✗ Failed to create user 'jdoe' (HTTP $HTTP_CODE)"
fi

# Create alex
echo "  Creating user 'alex'..."
CREATE_ALEX=$(curl -s -w "\n%{http_code}" -X POST "${KEYCLOAK_URL}/admin/realms/kie/users" \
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

HTTP_CODE=$(echo "$CREATE_ALEX" | tail -n1)
if [ "$HTTP_CODE" = "201" ] || [ "$HTTP_CODE" = "409" ]; then
  echo "  ✓ User 'alex' created (password: password)"
else
  echo "  ✗ Failed to create user 'alex' (HTTP $HTTP_CODE)"
fi

# Step 7: Assign roles to users
echo ""
echo "Step 7: Assigning roles to users..."

# Get user IDs
JDOE_ID=$(curl -s "${KEYCLOAK_URL}/admin/realms/kie/users?username=jdoe" \
  -H "Authorization: Bearer ${ADMIN_TOKEN}" | jq -r '.[0].id')

ALEX_ID=$(curl -s "${KEYCLOAK_URL}/admin/realms/kie/users?username=alex" \
  -H "Authorization: Bearer ${ADMIN_TOKEN}" | jq -r '.[0].id')

# Get role representations
MANAGERS_ROLE=$(curl -s "${KEYCLOAK_URL}/admin/realms/kie/roles/managers" \
  -H "Authorization: Bearer ${ADMIN_TOKEN}")
HR_ROLE=$(curl -s "${KEYCLOAK_URL}/admin/realms/kie/roles/HR" \
  -H "Authorization: Bearer ${ADMIN_TOKEN}")
IT_ROLE=$(curl -s "${KEYCLOAK_URL}/admin/realms/kie/roles/IT" \
  -H "Authorization: Bearer ${ADMIN_TOKEN}")

# Assign roles to jdoe
if [ -n "$JDOE_ID" ] && [ "$JDOE_ID" != "null" ]; then
  curl -s -X POST "${KEYCLOAK_URL}/admin/realms/kie/users/${JDOE_ID}/role-mappings/realm" \
    -H "Authorization: Bearer ${ADMIN_TOKEN}" \
    -H "Content-Type: application/json" \
    -d "[${MANAGERS_ROLE}, ${HR_ROLE}, ${IT_ROLE}]" > /dev/null
  echo "  ✓ Assigned roles to jdoe (managers, HR, IT)"
fi

# Assign roles to alex
if [ -n "$ALEX_ID" ] && [ "$ALEX_ID" != "null" ]; then
  curl -s -X POST "${KEYCLOAK_URL}/admin/realms/kie/users/${ALEX_ID}/role-mappings/realm" \
    -H "Authorization: Bearer ${ADMIN_TOKEN}" \
    -H "Content-Type: application/json" \
    -d "[${MANAGERS_ROLE}, ${HR_ROLE}, ${IT_ROLE}]" > /dev/null
  echo "  ✓ Assigned roles to alex (managers, HR, IT)"
fi

echo ""
echo "================================================"
echo "✅ Keycloak setup complete!"
echo "================================================"
echo ""
echo "Realm: kie"
echo "Client ID: kie-app"
echo "Client Secret: ${CLIENT_SECRET}"
echo ""
echo "Users created:"
echo "  - jdoe (password: password) - roles: managers, HR, IT"
echo "  - alex (password: password) - roles: managers, HR, IT"
echo ""
echo "Next steps:"
echo "1. Add the client secret to terraform/terraform.tfvars:"
echo "   oidc_secret = \"${CLIENT_SECRET}\""
echo ""
echo "2. Deploy the secured application:"
echo "   ./scripts/update-service.sh"
echo ""
echo "3. Test authentication:"
echo "   TOKEN=\$(curl -s -X POST \"${KEYCLOAK_URL}/realms/kie/protocol/openid-connect/token\" \\"
echo "     -d \"client_id=kie-app\" \\"
echo "     -d \"client_secret=${CLIENT_SECRET}\" \\"
echo "     -d \"username=jdoe\" \\"
echo "     -d \"password=password\" \\"
echo "     -d \"grant_type=password\" | jq -r '.access_token')"
echo ""
