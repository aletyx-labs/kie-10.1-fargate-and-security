#!/bin/bash
set -e

echo "Starting Keycloak in background..."

# Start Keycloak in dev mode in the background
/opt/keycloak/bin/kc.sh start-dev --import-realm --proxy-headers=xforwarded --hostname-strict=false &
KC_PID=$!

echo "Waiting for Keycloak to be ready..."

# Wait for Keycloak to be ready (check master realm endpoint - works in dev mode)
MAX_WAIT=180
WAIT_COUNT=0
until curl -sf http://localhost:8080/realms/master > /dev/null 2>&1; do
  WAIT_COUNT=$((WAIT_COUNT + 1))
  if [ $WAIT_COUNT -ge $MAX_WAIT ]; then
    echo "Keycloak failed to start within ${MAX_WAIT} seconds"
    exit 1
  fi
  echo "Waiting for Keycloak... ($WAIT_COUNT/$MAX_WAIT)"
  sleep 1
done

echo "Keycloak is ready. Configuring SSL settings..."

# Configure kcadm.sh to connect to local Keycloak
/opt/keycloak/bin/kcadm.sh config credentials \
  --server http://localhost:8080 \
  --realm master \
  --user "$KEYCLOAK_ADMIN" \
  --password "$KEYCLOAK_ADMIN_PASSWORD"

# Disable SSL requirement on master realm
echo "Disabling SSL requirement on master realm..."
/opt/keycloak/bin/kcadm.sh update realms/master -s sslRequired=NONE

# Disable SSL requirement on kie realm (if it exists)
echo "Disabling SSL requirement on kie realm..."
/opt/keycloak/bin/kcadm.sh update realms/kie -s sslRequired=NONE 2>/dev/null || echo "KIE realm not found or already configured"

echo "SSL configuration complete. Keycloak is ready for HTTP access."

# Wait for the Keycloak process to keep container running
wait $KC_PID
