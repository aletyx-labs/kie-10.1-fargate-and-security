#!/bin/bash

# Simple script to start a Four Eyes approval process
# Use the Management Console to view and complete tasks

# Configuration - using the deployed HTTPS endpoints
KIE_URL="https://kie.aletyx.dev"
KEYCLOAK_URL="https://keycloak.aletyx.dev/realms/kie"
CLIENT_ID="kie-app"
CLIENT_SECRET="secret"

# Default user (can override with first argument)
USER="${1:-jdoe}"
PASSWORD="${2:-password}"

echo "Starting Four Eyes Process..."
echo "  KIE App: $KIE_URL"
echo "  User: $USER"
echo ""

# Get token
echo "Getting token for $USER..."
TOKEN_RESPONSE=$(curl -s -X POST "${KEYCLOAK_URL}/protocol/openid-connect/token" \
  -d "client_id=${CLIENT_ID}" \
  -d "client_secret=${CLIENT_SECRET}" \
  -d "username=${USER}" \
  -d "password=${PASSWORD}" \
  -d "grant_type=password")

TOKEN=$(echo "$TOKEN_RESPONSE" | jq -r '.access_token')

if [ -z "$TOKEN" ] || [ "$TOKEN" = "null" ]; then
  echo "Failed to get token!"
  echo "Response: $TOKEN_RESPONSE"
  exit 1
fi
echo "Token obtained"
echo ""

# Start process
echo "Creating travel request..."
RESPONSE=$(curl -s -X POST "${KIE_URL}/travel" \
  -H "Authorization: Bearer ${TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{
    "request": {
      "firstName": "John",
      "lastName": "Doe",
      "email": "john.doe@example.com",
      "nationality": "American",
      "countryDestination": "Brazil"
    }
  }')

PROCESS_ID=$(echo "$RESPONSE" | jq -r '.id')

if [ -z "$PROCESS_ID" ] || [ "$PROCESS_ID" = "null" ]; then
  echo "Failed to create process!"
  echo "Response: $RESPONSE"
  exit 1
fi

echo "Process started successfully!"
echo ""
echo "Process ID: $PROCESS_ID"
echo ""
echo "Response:"
echo "$RESPONSE" | jq '.'
echo ""
echo "View in Management Console: https://console.aletyx.dev"
