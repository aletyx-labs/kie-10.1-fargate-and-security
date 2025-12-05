#!/bin/bash

KEYCLOAK_URL="https://keycloak-production-09cc.up.railway.app"
REALM="kogito-app"
RUNTIME_URL="http://kogito-foureyes-alb-1522601356.us-east-1.elb.amazonaws.com"
CLIENT_ID="kie-app"
CLIENT_SECRET="gaQlp0ooA9Z1v3v0BYSqcgomVf6SeDDk"

echo "================================================"
echo "Creating Process Instance (First Approval Only)"
echo "================================================"
echo ""

# Get token for jdoe
echo "1. Getting authentication token for jdoe..."
JDOE_TOKEN=$(curl -s -X POST "${KEYCLOAK_URL}/realms/${REALM}/protocol/openid-connect/token" \
  -d "client_id=${CLIENT_ID}" \
  -d "client_secret=${CLIENT_SECRET}" \
  -d "username=jdoe" \
  -d "password=password" \
  -d "grant_type=password" | jq -r '.access_token')

if [ -z "$JDOE_TOKEN" ] || [ "$JDOE_TOKEN" = "null" ]; then
  echo "✗ Failed to get token for jdoe"
  exit 1
fi
echo "✓ Token obtained for jdoe"
echo ""

# Create a travel request
echo "2. Creating a travel request process instance..."
PROCESS_RESPONSE=$(curl -s -X POST "${RUNTIME_URL}/travel" \
  -H "Authorization: Bearer ${JDOE_TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{
    "request": {
      "firstName": "Jane",
      "lastName": "Smith",
      "email": "jane.smith@example.com",
      "nationality": "Canadian",
      "destination": "Japan"
    }
  }')

PROCESS_ID=$(echo "$PROCESS_RESPONSE" | jq -r '.id')

if [ -z "$PROCESS_ID" ] || [ "$PROCESS_ID" = "null" ]; then
  echo "✗ Failed to create process instance"
  echo "Response: $PROCESS_RESPONSE"
  exit 1
fi

echo "✓ Process instance created!"
echo "  Process ID: $PROCESS_ID"
echo ""
echo "Process Details:"
echo "$PROCESS_RESPONSE" | jq '.'
echo ""

# Get user tasks
echo "3. Getting pending tasks for managers group..."
TASKS=$(curl -s "${RUNTIME_URL}/travel/${PROCESS_ID}/tasks?user=jdoe&group=managers" \
  -H "Authorization: Bearer ${JDOE_TOKEN}")

echo "Pending Tasks:"
echo "$TASKS" | jq '.'
echo ""

TASK_ID=$(echo "$TASKS" | jq -r '.[0].id')
TASK_NAME=$(echo "$TASKS" | jq -r '.[0].name')

if [ -z "$TASK_ID" ] || [ "$TASK_ID" = "null" ]; then
  echo "✗ No tasks found"
else
  echo "✓ Found task: $TASK_NAME (ID: $TASK_ID)"
  echo ""

  # Complete first approval
  echo "4. Completing first approval as jdoe..."
  COMPLETE_RESPONSE=$(curl -s -X POST "${RUNTIME_URL}/travel/${PROCESS_ID}/${TASK_NAME}/${TASK_ID}?user=jdoe&group=managers" \
    -H "Authorization: Bearer ${JDOE_TOKEN}" \
    -H "Content-Type: application/json" \
    -d '{
      "approved": "yes"
    }')

  echo "✓ First approval completed"
  echo ""
fi

echo "================================================"
echo "✅ Process Waiting for Second Approval!"
echo "================================================"
echo ""
echo "Process ID: $PROCESS_ID"
echo ""
echo "This process is now waiting for alex's approval."
echo "You can view it in the Management Console at:"
echo "  http://localhost:8380"
echo ""
echo "The process should show:"
echo "  - Status: Active/Running"
echo "  - First approval: Completed by jdoe"
echo "  - Second approval: Pending for alex"
echo ""
