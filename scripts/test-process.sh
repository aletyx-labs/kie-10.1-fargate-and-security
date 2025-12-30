#!/bin/bash

# Test script for Four Eyes approval workflow
# Automatically gets URLs from Terraform outputs

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

# Get configuration from Terraform
cd "$PROJECT_DIR/terraform"

RUNTIME_URL=$(terraform output -raw alb_url 2>/dev/null)
KEYCLOAK_REALM_URL=$(terraform output -raw keycloak_realm_url 2>/dev/null)
DEPLOY_KEYCLOAK=$(terraform output -raw deploy_keycloak 2>/dev/null)

cd "$PROJECT_DIR"

# Client configuration (matches the realm JSON)
CLIENT_ID="kie-app"
CLIENT_SECRET="secret"

echo "================================================"
echo "Testing Four Eyes Approval Process"
echo "================================================"
echo ""
echo "Application URL: $RUNTIME_URL"
echo "Keycloak URL: $KEYCLOAK_REALM_URL"
echo ""

# Get token for jdoe
echo "1. Getting authentication token for jdoe..."
JDOE_TOKEN=$(curl -s -X POST "${KEYCLOAK_REALM_URL}/protocol/openid-connect/token" \
  -d "client_id=${CLIENT_ID}" \
  -d "client_secret=${CLIENT_SECRET}" \
  -d "username=jdoe" \
  -d "password=password" \
  -d "grant_type=password" | jq -r '.access_token')

if [ -z "$JDOE_TOKEN" ] || [ "$JDOE_TOKEN" = "null" ]; then
  echo "Failed to get token for jdoe"
  echo "Make sure Keycloak is running and healthy."
  exit 1
fi
echo "Token obtained for jdoe"
echo ""

# Create a travel request
echo "2. Creating a travel request process instance..."
PROCESS_RESPONSE=$(curl -s -X POST "${RUNTIME_URL}/travel" \
  -H "Authorization: Bearer ${JDOE_TOKEN}" \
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

PROCESS_ID=$(echo "$PROCESS_RESPONSE" | jq -r '.id')

if [ -z "$PROCESS_ID" ] || [ "$PROCESS_ID" = "null" ]; then
  echo "Failed to create process instance"
  echo "Response: $PROCESS_RESPONSE"
  exit 1
fi

echo "Process instance created!"
echo "  Process ID: $PROCESS_ID"
echo ""
echo "Process Details:"
echo "$PROCESS_RESPONSE" | jq '.'
echo ""

# Get user tasks
echo "3. Getting pending tasks for managers group..."
sleep 2  # Wait for task to be created
TASKS=$(curl -s "${RUNTIME_URL}/travel/${PROCESS_ID}/tasks?user=jdoe&group=managers" \
  -H "Authorization: Bearer ${JDOE_TOKEN}")

echo "Pending Tasks:"
echo "$TASKS" | jq '.'
echo ""

TASK_ID=$(echo "$TASKS" | jq -r '.[0].id')
TASK_NAME=$(echo "$TASKS" | jq -r '.[0].name')

if [ -z "$TASK_ID" ] || [ "$TASK_ID" = "null" ]; then
  echo "No tasks found"
else
  echo "Found task: $TASK_NAME (ID: $TASK_ID)"
  echo ""

  # Complete first approval
  echo "4. Completing first approval as jdoe..."
  COMPLETE_RESPONSE=$(curl -s -X POST "${RUNTIME_URL}/travel/${PROCESS_ID}/${TASK_NAME}/${TASK_ID}?user=jdoe&group=managers" \
    -H "Authorization: Bearer ${JDOE_TOKEN}" \
    -H "Content-Type: application/json" \
    -d '{
      "approved": true
    }')

  echo "First approval completed"
  echo "Response: $COMPLETE_RESPONSE" | jq '.'
  echo ""

  # Get token for alex (second approver)
  echo "5. Getting authentication token for alex (second approver)..."
  ALEX_TOKEN=$(curl -s -X POST "${KEYCLOAK_REALM_URL}/protocol/openid-connect/token" \
    -d "client_id=${CLIENT_ID}" \
    -d "client_secret=${CLIENT_SECRET}" \
    -d "username=alex" \
    -d "password=password" \
    -d "grant_type=password" | jq -r '.access_token')

  echo "Token obtained for alex"
  echo ""

  # Get second approval task
  echo "6. Getting second approval task for alex..."
  sleep 2  # Wait for task to be created
  TASKS2=$(curl -s "${RUNTIME_URL}/travel/${PROCESS_ID}/tasks?user=alex&group=managers" \
    -H "Authorization: Bearer ${ALEX_TOKEN}")

  echo "Pending Tasks for alex:"
  echo "$TASKS2" | jq '.'
  echo ""

  TASK_ID2=$(echo "$TASKS2" | jq -r '.[0].id')
  TASK_NAME2=$(echo "$TASKS2" | jq -r '.[0].name')

  if [ -z "$TASK_ID2" ] || [ "$TASK_ID2" = "null" ]; then
    echo "No tasks found for alex"
    echo "Note: Four-eyes principle requires a DIFFERENT user for second approval."
  else
    echo "Found task: $TASK_NAME2 (ID: $TASK_ID2)"
    echo ""

    # Complete second approval
    echo "7. Completing second approval as alex..."
    COMPLETE_RESPONSE2=$(curl -s -X POST "${RUNTIME_URL}/travel/${PROCESS_ID}/${TASK_NAME2}/${TASK_ID2}?user=alex&group=managers" \
      -H "Authorization: Bearer ${ALEX_TOKEN}" \
      -H "Content-Type: application/json" \
      -d '{
        "approved": true
      }')

    echo "Second approval completed"
    echo "Response: $COMPLETE_RESPONSE2" | jq '.'
    echo ""
  fi
fi

# Check process status
echo "8. Checking final process status..."
FINAL_STATUS=$(curl -s "${RUNTIME_URL}/travel/${PROCESS_ID}" \
  -H "Authorization: Bearer ${JDOE_TOKEN}")

echo "Final Process Status:"
echo "$FINAL_STATUS" | jq '.'
echo ""

echo "================================================"
echo "Four Eyes Process Test Complete!"
echo "================================================"
echo ""
echo "Process ID: $PROCESS_ID"
echo ""
echo "Approval Chain:"
echo "  1st Approver: jdoe"
echo "  2nd Approver: alex"
echo ""
