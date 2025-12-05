#!/bin/bash

# Test CORS headers
ALB_URL="http://kogito-foureyes-alb-1522601356.us-east-1.elb.amazonaws.com"

echo "Testing CORS headers from localhost:8380..."
echo ""

curl -i -X OPTIONS "${ALB_URL}/graphql" \
  -H "Origin: http://localhost:8380" \
  -H "Access-Control-Request-Method: POST" \
  -H "Access-Control-Request-Headers: content-type" \
  2>&1 | grep -E "(HTTP|Access-Control)"

echo ""
echo "If you see 'Access-Control-Allow-Origin: http://localhost:8380', CORS is working!"
