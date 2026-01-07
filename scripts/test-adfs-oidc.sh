#!/bin/bash

# ADFS OIDC Testing Script
# This script helps you test your ADFS OIDC configuration before deploying

set -e

echo "================================================"
echo "ADFS OIDC Configuration Tester"
echo "================================================"
echo ""

# Check for required tools
for tool in curl jq base64; do
    if ! command -v $tool &> /dev/null; then
        echo "ERROR: $tool is not installed"
        exit 1
    fi
done

# Get ADFS URL from user
read -p "Enter your ADFS URL (e.g., https://adfs.customer.com): " ADFS_BASE_URL
ADFS_BASE_URL=${ADFS_BASE_URL%/}  # Remove trailing slash

echo ""
echo "================================================"
echo "Test 1: Discovery Endpoint"
echo "================================================"
echo "Testing: ${ADFS_BASE_URL}/adfs/.well-known/openid-configuration"
echo ""

DISCOVERY_RESPONSE=$(curl -s -w "\n%{http_code}" "${ADFS_BASE_URL}/adfs/.well-known/openid-configuration" 2>&1)
HTTP_CODE=$(echo "$DISCOVERY_RESPONSE" | tail -n 1)
RESPONSE_BODY=$(echo "$DISCOVERY_RESPONSE" | sed '$d')

if [ "$HTTP_CODE" = "200" ]; then
    echo "✅ SUCCESS: Discovery endpoint is accessible"
    echo ""
    echo "Key Endpoints:"
    echo "$RESPONSE_BODY" | jq -r '
        "  Issuer:             " + .issuer,
        "  Authorization:      " + .authorization_endpoint,
        "  Token:              " + .token_endpoint,
        "  UserInfo:           " + .userinfo_endpoint,
        "  JWKS:               " + .jwks_uri
    '
    echo ""
    echo "Supported Scopes:"
    echo "$RESPONSE_BODY" | jq -r '.scopes_supported | join(", ")' | sed 's/^/  /'
    echo ""

    # Save for later use
    AUTH_ENDPOINT=$(echo "$RESPONSE_BODY" | jq -r '.authorization_endpoint')
    TOKEN_ENDPOINT=$(echo "$RESPONSE_BODY" | jq -r '.token_endpoint')
    ISSUER=$(echo "$RESPONSE_BODY" | jq -r '.issuer')
else
    echo "❌ FAILED: HTTP $HTTP_CODE"
    echo "Response: $RESPONSE_BODY"
    echo ""
    echo "Possible issues:"
    echo "  - ADFS URL is incorrect"
    echo "  - ADFS OIDC is not enabled"
    echo "  - Network/firewall blocking access"
    echo "  - SSL certificate issues"
    exit 1
fi

echo ""
read -p "Continue to test client credentials? (y/n): " continue
if [ "$continue" != "y" ]; then
    exit 0
fi

echo ""
echo "================================================"
echo "Test 2: Client Credentials Flow"
echo "================================================"
echo ""

read -p "Enter your Client ID (e.g., kie-app): " CLIENT_ID
read -s -p "Enter your Client Secret: " CLIENT_SECRET
echo ""
echo ""

echo "Testing token endpoint..."
TOKEN_RESPONSE=$(curl -s -w "\n%{http_code}" -X POST "${TOKEN_ENDPOINT}" \
    -H "Content-Type: application/x-www-form-urlencoded" \
    -d "grant_type=client_credentials" \
    -d "client_id=${CLIENT_ID}" \
    -d "client_secret=${CLIENT_SECRET}" \
    -d "scope=openid" 2>&1)

HTTP_CODE=$(echo "$TOKEN_RESPONSE" | tail -n 1)
RESPONSE_BODY=$(echo "$TOKEN_RESPONSE" | sed '$d')

if [ "$HTTP_CODE" = "200" ]; then
    echo "✅ SUCCESS: Client credentials are valid"
    echo ""

    ACCESS_TOKEN=$(echo "$RESPONSE_BODY" | jq -r '.access_token // empty')
    ID_TOKEN=$(echo "$RESPONSE_BODY" | jq -r '.id_token // empty')

    if [ -n "$ID_TOKEN" ]; then
        echo "ID Token received. Decoding..."
        echo ""

        # Decode ID token (get payload part)
        PAYLOAD=$(echo "$ID_TOKEN" | cut -d. -f2)
        # Add padding if needed for base64 decode
        PADDING_LENGTH=$((4 - ${#PAYLOAD} % 4))
        if [ $PADDING_LENGTH -ne 4 ]; then
            PAYLOAD="${PAYLOAD}$(printf '%*s' $PADDING_LENGTH '' | tr ' ' '=')"
        fi

        DECODED=$(echo "$PAYLOAD" | base64 -d 2>/dev/null || echo "$PAYLOAD" | base64 -D 2>/dev/null)

        echo "Token Claims:"
        echo "$DECODED" | jq . 2>/dev/null || echo "$DECODED"
        echo ""

        # Check for required claims
        echo "Checking required claims:"
        for claim in iss sub aud; do
            value=$(echo "$DECODED" | jq -r ".$claim // empty" 2>/dev/null)
            if [ -n "$value" ]; then
                echo "  ✅ $claim: $value"
            else
                echo "  ❌ $claim: MISSING"
            fi
        done
        echo ""

        # Check for optional but important claims
        echo "Checking optional claims:"
        for claim in email preferred_username groups; do
            value=$(echo "$DECODED" | jq -r ".$claim // empty" 2>/dev/null)
            if [ -n "$value" ]; then
                echo "  ✅ $claim: $value"
            else
                echo "  ⚠️  $claim: Not present (may need to configure issuance transform rules)"
            fi
        done
    else
        echo "⚠️  No ID token received (only access token)"
        echo "This is normal for client_credentials flow"
    fi
else
    echo "❌ FAILED: HTTP $HTTP_CODE"
    echo "Response: $RESPONSE_BODY"
    echo ""
    echo "Possible issues:"
    echo "  - Client ID is incorrect"
    echo "  - Client Secret is incorrect"
    echo "  - Client not configured in ADFS"
    echo "  - Client not granted necessary permissions"
    exit 1
fi

echo ""
echo "================================================"
echo "Test 3: Authorization Code Flow (Manual)"
echo "================================================"
echo ""

read -p "Enter your redirect URI (e.g., https://console-adfs.aletyx.dev/callback): " REDIRECT_URI

STATE=$(openssl rand -hex 16 2>/dev/null || cat /dev/urandom | head -c 16 | xxd -p)
NONCE=$(openssl rand -hex 16 2>/dev/null || cat /dev/urandom | head -c 16 | xxd -p)

AUTH_URL="${AUTH_ENDPOINT}?response_type=code&client_id=${CLIENT_ID}&redirect_uri=${REDIRECT_URI}&scope=openid%20profile%20email&state=${STATE}&nonce=${NONCE}"

echo "Step 1: Open this URL in your browser:"
echo ""
echo "$AUTH_URL"
echo ""
echo "Step 2: Log in with your Active Directory credentials"
echo "Step 3: You'll be redirected to: ${REDIRECT_URI}?code=XXX&state=XXX"
echo "Step 4: Copy the authorization code from the URL"
echo ""

read -p "Enter the authorization code from the redirect: " AUTH_CODE

if [ -z "$AUTH_CODE" ]; then
    echo "No authorization code provided. Skipping token exchange."
    exit 0
fi

echo ""
echo "Exchanging authorization code for tokens..."

TOKEN_EXCHANGE_RESPONSE=$(curl -s -w "\n%{http_code}" -X POST "${TOKEN_ENDPOINT}" \
    -H "Content-Type: application/x-www-form-urlencoded" \
    -d "grant_type=authorization_code" \
    -d "code=${AUTH_CODE}" \
    -d "client_id=${CLIENT_ID}" \
    -d "client_secret=${CLIENT_SECRET}" \
    -d "redirect_uri=${REDIRECT_URI}" 2>&1)

HTTP_CODE=$(echo "$TOKEN_EXCHANGE_RESPONSE" | tail -n 1)
RESPONSE_BODY=$(echo "$TOKEN_EXCHANGE_RESPONSE" | sed '$d')

if [ "$HTTP_CODE" = "200" ]; then
    echo "✅ SUCCESS: Token exchange successful"
    echo ""

    ID_TOKEN=$(echo "$RESPONSE_BODY" | jq -r '.id_token // empty')

    if [ -n "$ID_TOKEN" ]; then
        echo "User ID Token received. Decoding..."
        echo ""

        # Decode ID token
        PAYLOAD=$(echo "$ID_TOKEN" | cut -d. -f2)
        PADDING_LENGTH=$((4 - ${#PAYLOAD} % 4))
        if [ $PADDING_LENGTH -ne 4 ]; then
            PAYLOAD="${PAYLOAD}$(printf '%*s' $PADDING_LENGTH '' | tr ' ' '=')"
        fi

        DECODED=$(echo "$PAYLOAD" | base64 -d 2>/dev/null || echo "$PAYLOAD" | base64 -D 2>/dev/null)

        echo "User Token Claims:"
        echo "$DECODED" | jq . 2>/dev/null || echo "$DECODED"
        echo ""

        # Extract specific claims
        EMAIL=$(echo "$DECODED" | jq -r '.email // empty' 2>/dev/null)
        USERNAME=$(echo "$DECODED" | jq -r '.preferred_username // empty' 2>/dev/null)
        GROUPS=$(echo "$DECODED" | jq -r '.groups // empty' 2>/dev/null)

        echo "Summary:"
        echo "  User: ${USERNAME:-N/A}"
        echo "  Email: ${EMAIL:-N/A}"
        echo "  Groups: ${GROUPS:-N/A}"
        echo ""

        # Check for managers group
        if echo "$DECODED" | jq -e '.groups | select(. != null) | any(. == "managers" or . == "KIE-Managers")' &>/dev/null; then
            echo "✅ User has 'managers' group - Can approve in Four Eyes workflow"
        else
            echo "⚠️  User does NOT have 'managers' group - Cannot approve requests"
            echo "   Add user to KIE-Managers AD group"
        fi
    fi
else
    echo "❌ FAILED: HTTP $HTTP_CODE"
    echo "Response: $RESPONSE_BODY"
    echo ""
    echo "Possible issues:"
    echo "  - Authorization code expired (codes are single-use and short-lived)"
    echo "  - Redirect URI doesn't match ADFS configuration"
    echo "  - Client secret incorrect"
fi

echo ""
echo "================================================"
echo "Testing Complete"
echo "================================================"
echo ""
echo "Configuration for terraform-adfs.tfvars:"
echo ""
echo "external_oidc_url = \"${ISSUER}\""
echo "oidc_secret       = \"${CLIENT_SECRET}\""
echo ""
echo "Next steps:"
echo "1. Configure terraform-adfs.tfvars with values above"
echo "2. Ensure users are in correct AD groups (KIE-Managers, KIE-IT, KIE-HR)"
echo "3. Configure ADFS issuance transform rules for 'groups' claim"
echo "4. Run ./scripts/deploy-adfs.sh"
