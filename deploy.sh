#!/bin/bash
set -e

# Usage: bash deploy.sh [environment] [instance-name] [domain-name]
#
# Examples:
#   bash deploy.sh production my-game                          # No custom domain
#   bash deploy.sh production my-game game.aws.manny.app       # With custom domain
#
# Environment variables:
#   AWS_REGION   — Stack region (default: ap-southeast-1)
#   AWS_PROFILE  — AWS CLI profile (default: mannylee+sandbox-Admin)

SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
cd "$SCRIPT_DIR"

ENVIRONMENT=${1:-production}
INSTANCE_NAME=${2:-hohohold-my-beer}
DOMAIN_NAME=${3:-}
STACK_NAME="${INSTANCE_NAME}-${ENVIRONMENT}"
REGION=${AWS_REGION:-ap-southeast-1}
AWS_PROFILE=${AWS_PROFILE:-"mannylee+sandbox-Admin"}

echo "Deploying ${INSTANCE_NAME} to ${ENVIRONMENT}..."
echo "Working directory: $(pwd)"
echo "AWS Profile: ${AWS_PROFILE}"
if [ -n "$DOMAIN_NAME" ]; then
  echo "Custom domain: ${DOMAIN_NAME}"
fi

# Create temp directory
mkdir -p temp

# ─── Custom Domain Setup ───────────────────────────────────────────────────────
# If a domain name is provided, automatically:
#   1. Find the parent hosted zone in Route 53
#   2. Request ACM certificates in us-east-1 (CloudFront) and stack region (API Gateway)
#   3. Create DNS validation records
#   4. Wait for both certificates to be issued
CFN_DOMAIN_PARAMS=""

if [ -n "$DOMAIN_NAME" ]; then
  echo ""
  echo "═══ Custom Domain Setup ═══"

  # --- Find the hosted zone ---
  # Strip subdomains to find the matching public hosted zone.
  # e.g. game.aws.manny.app → try aws.manny.app → manny.app → ...
  echo "Looking up hosted zone for ${DOMAIN_NAME}..."
  HOSTED_ZONE_ID=""
  LOOKUP_DOMAIN="${DOMAIN_NAME}"
  while [ -n "$LOOKUP_DOMAIN" ]; do
    # Try to find a hosted zone matching this domain
    HOSTED_ZONE_ID=$(aws route53 list-hosted-zones-by-name \
      --dns-name "${LOOKUP_DOMAIN}." \
      --max-items 1 \
      --query "HostedZones[?Name=='${LOOKUP_DOMAIN}.'] | [?Config.PrivateZone==\`false\`].Id" \
      --output text \
      --profile ${AWS_PROFILE} \
      --no-cli-pager | head -1)

    if [ -n "$HOSTED_ZONE_ID" ] && [ "$HOSTED_ZONE_ID" != "None" ]; then
      # Clean up the /hostedzone/ prefix
      HOSTED_ZONE_ID=$(echo "$HOSTED_ZONE_ID" | sed 's|/hostedzone/||')
      echo "  Found hosted zone: ${HOSTED_ZONE_ID} (${LOOKUP_DOMAIN})"
      break
    fi

    # Strip the leftmost label and try the parent domain
    LOOKUP_DOMAIN="${LOOKUP_DOMAIN#*.}"
    # If there's no dot left, we've exhausted all options
    if ! echo "$LOOKUP_DOMAIN" | grep -q '\.'; then
      break
    fi
  done

  if [ -z "$HOSTED_ZONE_ID" ] || [ "$HOSTED_ZONE_ID" = "None" ]; then
    echo "❌ Could not find a public hosted zone for ${DOMAIN_NAME}"
    echo "   Make sure you have a public hosted zone in Route 53 for the parent domain."
    exit 1
  fi

  # --- Request or find ACM certificates ---
  # We need:
  #   1. CloudFront cert in us-east-1 covering: DOMAIN_NAME
  #   2. Regional cert in REGION covering: api.DOMAIN_NAME, ws.DOMAIN_NAME

  # Helper: find an existing ISSUED cert that covers the required domains
  find_cert() {
    local cert_region=$1
    shift
    local required_domains=("$@")

    # List all issued certs in the region
    local cert_arns=$(aws acm list-certificates \
      --certificate-statuses ISSUED \
      --region "${cert_region}" \
      --profile ${AWS_PROFILE} \
      --query 'CertificateSummaryList[].CertificateArn' \
      --output text \
      --no-cli-pager)

    for arn in $cert_arns; do
      local sans=$(aws acm describe-certificate \
        --certificate-arn "$arn" \
        --region "${cert_region}" \
        --profile ${AWS_PROFILE} \
        --query 'Certificate.SubjectAlternativeNames[]' \
        --output text \
        --no-cli-pager)

      local all_covered=true
      for domain in "${required_domains[@]}"; do
        if ! echo "$sans" | grep -qw "$domain"; then
          # Check for wildcard match
          local wildcard="*.$(echo "$domain" | cut -d. -f2-)"
          if ! echo "$sans" | grep -qw "$wildcard"; then
            all_covered=false
            break
          fi
        fi
      done

      if $all_covered; then
        echo "$arn"
        return 0
      fi
    done
    return 1
  }

  # Helper: request a cert and create DNS validation records
  request_and_validate_cert() {
    local cert_region=$1
    local primary_domain=$2
    shift 2
    local alt_domains=("$@")

    local san_args=""
    if [ ${#alt_domains[@]} -gt 0 ]; then
      san_args="--subject-alternative-names ${alt_domains[*]}"
    fi

    echo "  Requesting certificate in ${cert_region} for ${primary_domain} ${alt_domains[*]}..." >&2
    local cert_arn=$(aws acm request-certificate \
      --domain-name "${primary_domain}" \
      ${san_args} \
      --validation-method DNS \
      --region "${cert_region}" \
      --profile ${AWS_PROFILE} \
      --query 'CertificateArn' \
      --output text \
      --no-cli-pager)

    echo "  Certificate ARN: ${cert_arn}" >&2

    # Wait a moment for ACM to generate validation records
    echo "  Waiting for validation records..." >&2
    sleep 5

    # Get DNS validation records
    local validation_options=$(aws acm describe-certificate \
      --certificate-arn "${cert_arn}" \
      --region "${cert_region}" \
      --profile ${AWS_PROFILE} \
      --query 'Certificate.DomainValidationOptions' \
      --output json \
      --no-cli-pager)

    # Create DNS validation records (deduplicate by CNAME name since wildcard shares the same record)
    local seen_names=""
    local record_count=$(echo "$validation_options" | python3 -c "import sys,json; print(len(json.load(sys.stdin)))")
    for i in $(seq 0 $((record_count - 1))); do
      local cname_name=$(echo "$validation_options" | python3 -c "import sys,json; d=json.load(sys.stdin)[$i]; print(d.get('ResourceRecord',{}).get('Name',''))")
      local cname_value=$(echo "$validation_options" | python3 -c "import sys,json; d=json.load(sys.stdin)[$i]; print(d.get('ResourceRecord',{}).get('Value',''))")

      if [ -z "$cname_name" ] || [ -z "$cname_value" ]; then
        continue
      fi

      # Skip if we've already created this record (wildcard + root share the same validation)
      if echo "$seen_names" | grep -q "$cname_name"; then
        continue
      fi
      seen_names="${seen_names} ${cname_name}"

      echo "  Creating validation record: ${cname_name} → ${cname_value}" >&2
      aws route53 change-resource-record-sets \
        --hosted-zone-id "${HOSTED_ZONE_ID}" \
        --change-batch "{
          \"Changes\": [{
            \"Action\": \"UPSERT\",
            \"ResourceRecordSet\": {
              \"Name\": \"${cname_name}\",
              \"Type\": \"CNAME\",
              \"TTL\": 300,
              \"ResourceRecords\": [{\"Value\": \"${cname_value}\"}]
            }
          }]
        }" \
        --profile ${AWS_PROFILE} \
        --no-cli-pager > /dev/null
    done

    # Only the ARN goes to stdout (captured by caller)
    echo "$cert_arn"
  }

  # --- CloudFront certificate (us-east-1) ---
  echo "Checking for CloudFront certificate (us-east-1)..."
  CF_CERT_ARN=$(find_cert "us-east-1" "${DOMAIN_NAME}" || true)

  if [ -n "$CF_CERT_ARN" ]; then
    echo "  Found existing certificate: ${CF_CERT_ARN}"
  else
    CF_CERT_ARN=$(request_and_validate_cert "us-east-1" "${DOMAIN_NAME}")
  fi

  # --- Regional certificate (stack region) ---
  echo "Checking for regional certificate (${REGION})..."
  REGIONAL_CERT_ARN=$(find_cert "${REGION}" "api.${DOMAIN_NAME}" "ws.${DOMAIN_NAME}" || true)

  if [ -n "$REGIONAL_CERT_ARN" ]; then
    echo "  Found existing certificate: ${REGIONAL_CERT_ARN}"
  else
    REGIONAL_CERT_ARN=$(request_and_validate_cert "${REGION}" "api.${DOMAIN_NAME}" "ws.${DOMAIN_NAME}")
  fi

  # --- Wait for certificates to be issued ---
  echo "Waiting for certificates to be issued (this may take a few minutes)..."

  echo "  Waiting for CloudFront cert..."
  aws acm wait certificate-validated \
    --certificate-arn "${CF_CERT_ARN}" \
    --region us-east-1 \
    --profile ${AWS_PROFILE} \
    --no-cli-pager 2>/dev/null || true
  # Verify it's actually issued
  CF_CERT_STATUS=$(aws acm describe-certificate \
    --certificate-arn "${CF_CERT_ARN}" \
    --region us-east-1 \
    --profile ${AWS_PROFILE} \
    --query 'Certificate.Status' \
    --output text \
    --no-cli-pager)
  if [ "$CF_CERT_STATUS" != "ISSUED" ]; then
    echo "❌ CloudFront certificate not issued (status: ${CF_CERT_STATUS}). Check ACM in us-east-1."
    exit 1
  fi
  echo "  ✓ CloudFront certificate issued"

  echo "  Waiting for regional cert..."
  aws acm wait certificate-validated \
    --certificate-arn "${REGIONAL_CERT_ARN}" \
    --region ${REGION} \
    --profile ${AWS_PROFILE} \
    --no-cli-pager 2>/dev/null || true
  REGIONAL_CERT_STATUS=$(aws acm describe-certificate \
    --certificate-arn "${REGIONAL_CERT_ARN}" \
    --region ${REGION} \
    --profile ${AWS_PROFILE} \
    --query 'Certificate.Status' \
    --output text \
    --no-cli-pager)
  if [ "$REGIONAL_CERT_STATUS" != "ISSUED" ]; then
    echo "❌ Regional certificate not issued (status: ${REGIONAL_CERT_STATUS}). Check ACM in ${REGION}."
    exit 1
  fi
  echo "  ✓ Regional certificate issued"

  CFN_DOMAIN_PARAMS="DomainName=${DOMAIN_NAME} HostedZoneId=${HOSTED_ZONE_ID} CertificateArnCloudFront=${CF_CERT_ARN} CertificateArnRegional=${REGIONAL_CERT_ARN}"
  echo ""
  echo "═══ Custom Domain Setup Complete ═══"
  echo ""
fi

# Package Lambda functions
echo "Packaging Lambda functions..."
cd backend/lambda
zip -r ../../temp/get_leaderboard.zip get_leaderboard.py
zip -r ../../temp/score_update.zip score_update.py
zip -r ../../temp/websocket_handler.zip websocket_handler.py
zip -r ../../temp/check_name.zip check_name.py
zip -r ../../temp/check_admin.zip check_admin.py
zip -r ../../temp/get_leaderboard_state.zip get_leaderboard_state.py
zip -r ../../temp/get_config.zip get_config.py
zip -r ../../temp/change_name.zip change_name.py
zip -r ../../temp/get_player_score.zip get_player_score.py
cd ../..

# Deploy CloudFormation stack
echo "Deploying CloudFormation stack..."
aws cloudformation deploy \
  --template-file infrastructure/cloudformation.yaml \
  --stack-name ${STACK_NAME} \
  --parameter-overrides Environment=${ENVIRONMENT} InstanceName=${INSTANCE_NAME} ${CFN_DOMAIN_PARAMS} \
  --capabilities CAPABILITY_IAM \
  --region ${REGION} \
  --profile ${AWS_PROFILE} \
  --no-cli-pager

# Get stack outputs
echo "Getting stack outputs..."
HTTP_API_URL=$(aws cloudformation describe-stacks \
  --stack-name ${STACK_NAME} \
  --query 'Stacks[0].Outputs[?OutputKey==`HttpApiUrl`].OutputValue' \
  --output text \
  --region ${REGION} \
  --profile ${AWS_PROFILE} \
  --no-cli-pager)

WS_API_URL=$(aws cloudformation describe-stacks \
  --stack-name ${STACK_NAME} \
  --query 'Stacks[0].Outputs[?OutputKey==`WebSocketApiUrl`].OutputValue' \
  --output text \
  --region ${REGION} \
  --profile ${AWS_PROFILE} \
  --no-cli-pager)

BUCKET_NAME=$(aws cloudformation describe-stacks \
  --stack-name ${STACK_NAME} \
  --query 'Stacks[0].Outputs[?OutputKey==`FrontendBucket`].OutputValue' \
  --output text \
  --region ${REGION} \
  --profile ${AWS_PROFILE} \
  --no-cli-pager)

CLOUDFRONT_URL=$(aws cloudformation describe-stacks \
  --stack-name ${STACK_NAME} \
  --query 'Stacks[0].Outputs[?OutputKey==`CloudFrontUrl`].OutputValue' \
  --output text \
  --region ${REGION} \
  --profile ${AWS_PROFILE} \
  --no-cli-pager)

echo "HTTP API URL: ${HTTP_API_URL}"
echo "WebSocket URL: ${WS_API_URL}"
echo "CloudFront URL: https://${CLOUDFRONT_URL}"

# Update Lambda function code
echo "Updating Lambda functions..."

# Get actual function names from CloudFormation
LEADERBOARD_FUNCTION=$(aws cloudformation describe-stack-resources \
  --stack-name ${STACK_NAME} \
  --region ${REGION} \
  --profile ${AWS_PROFILE} \
  --query "StackResources[?LogicalResourceId=='GetLeaderboardFunction'].PhysicalResourceId" \
  --output text \
  --no-cli-pager)

SCORE_FUNCTION=$(aws cloudformation describe-stack-resources \
  --stack-name ${STACK_NAME} \
  --region ${REGION} \
  --profile ${AWS_PROFILE} \
  --query "StackResources[?LogicalResourceId=='ScoreUpdateFunction'].PhysicalResourceId" \
  --output text \
  --no-cli-pager)

WEBSOCKET_FUNCTION=$(aws cloudformation describe-stack-resources \
  --stack-name ${STACK_NAME} \
  --region ${REGION} \
  --profile ${AWS_PROFILE} \
  --query "StackResources[?LogicalResourceId=='WebSocketFunction'].PhysicalResourceId" \
  --output text \
  --no-cli-pager)

CHECK_NAME_FUNCTION=$(aws cloudformation describe-stack-resources --stack-name ${STACK_NAME} --region ${REGION} --profile ${AWS_PROFILE} --query "StackResources[?LogicalResourceId=='CheckNameFunction'].PhysicalResourceId" --output text --no-cli-pager)

CHECK_ADMIN_FUNCTION=$(aws cloudformation describe-stack-resources --stack-name ${STACK_NAME} --region ${REGION} --profile ${AWS_PROFILE} --query "StackResources[?LogicalResourceId=='CheckAdminFunction'].PhysicalResourceId" --output text --no-cli-pager)

LEADERBOARD_STATE_FUNCTION=$(aws cloudformation describe-stack-resources --stack-name ${STACK_NAME} --region ${REGION} --profile ${AWS_PROFILE} --query "StackResources[?LogicalResourceId=='GetLeaderboardStateFunction'].PhysicalResourceId" --output text --no-cli-pager)

GET_CONFIG_FUNCTION=$(aws cloudformation describe-stack-resources --stack-name ${STACK_NAME} --region ${REGION} --profile ${AWS_PROFILE} --query "StackResources[?LogicalResourceId=='GetConfigFunction'].PhysicalResourceId" --output text --no-cli-pager)

# Update each function
aws lambda update-function-code \
  --function-name ${LEADERBOARD_FUNCTION} \
  --zip-file fileb://temp/get_leaderboard.zip \
  --region ${REGION} \
  --profile ${AWS_PROFILE} \
  --no-cli-pager > /dev/null

aws lambda update-function-code \
  --function-name ${SCORE_FUNCTION} \
  --zip-file fileb://temp/score_update.zip \
  --region ${REGION} \
  --profile ${AWS_PROFILE} \
  --no-cli-pager > /dev/null

aws lambda update-function-code \
  --function-name ${WEBSOCKET_FUNCTION} \
  --zip-file fileb://temp/websocket_handler.zip \
  --region ${REGION} \
  --profile ${AWS_PROFILE} \
  --no-cli-pager > /dev/null

if [ -n "$CHECK_NAME_FUNCTION" ]; then
  aws lambda update-function-code --function-name ${CHECK_NAME_FUNCTION} --zip-file fileb://temp/check_name.zip --region ${REGION} --profile ${AWS_PROFILE} --no-cli-pager > /dev/null
fi

if [ -n "$CHECK_ADMIN_FUNCTION" ]; then
  aws lambda update-function-code --function-name ${CHECK_ADMIN_FUNCTION} --zip-file fileb://temp/check_admin.zip --region ${REGION} --profile ${AWS_PROFILE} --no-cli-pager > /dev/null
fi

if [ -n "$LEADERBOARD_STATE_FUNCTION" ]; then
  aws lambda update-function-code --function-name ${LEADERBOARD_STATE_FUNCTION} --zip-file fileb://temp/get_leaderboard_state.zip --region ${REGION} --profile ${AWS_PROFILE} --no-cli-pager > /dev/null
fi

if [ -n "$GET_CONFIG_FUNCTION" ]; then
  aws lambda update-function-code --function-name ${GET_CONFIG_FUNCTION} --zip-file fileb://temp/get_config.zip --region ${REGION} --profile ${AWS_PROFILE} --no-cli-pager > /dev/null
fi

CHANGE_NAME_FUNCTION=$(aws cloudformation describe-stack-resources --stack-name ${STACK_NAME} --region ${REGION} --profile ${AWS_PROFILE} --query "StackResources[?LogicalResourceId=='ChangeNameFunction'].PhysicalResourceId" --output text --no-cli-pager)
if [ -n "$CHANGE_NAME_FUNCTION" ]; then
  aws lambda update-function-code --function-name ${CHANGE_NAME_FUNCTION} --zip-file fileb://temp/change_name.zip --region ${REGION} --profile ${AWS_PROFILE} --no-cli-pager > /dev/null
fi

PLAYER_SCORE_FUNCTION=$(aws cloudformation describe-stack-resources --stack-name ${STACK_NAME} --region ${REGION} --profile ${AWS_PROFILE} --query "StackResources[?LogicalResourceId=='GetPlayerScoreFunction'].PhysicalResourceId" --output text --no-cli-pager)
if [ -n "$PLAYER_SCORE_FUNCTION" ]; then
  aws lambda update-function-code --function-name ${PLAYER_SCORE_FUNCTION} --zip-file fileb://temp/get_player_score.zip --region ${REGION} --profile ${AWS_PROFILE} --no-cli-pager > /dev/null
fi

echo "✓ Lambda functions updated"

# Seed game configuration in DynamoDB
# Sets game_end_time to 1 week from now (19:00 local time) if not already set
echo "Seeding game configuration..."
CONFIG_TABLE="${INSTANCE_NAME}-config-${ENVIRONMENT}"
GAME_END_EPOCH=$(python3 -c "
from datetime import datetime, timedelta
end = datetime.now().replace(hour=19, minute=0, second=0, microsecond=0) + timedelta(weeks=1)
print(int(end.timestamp()))
")

# Only set if the config key doesn't already exist (don't overwrite on redeploys)
EXISTING=$(aws dynamodb get-item \
  --table-name "${CONFIG_TABLE}" \
  --key '{"configKey": {"S": "game_end_time"}}' \
  --region ${REGION} \
  --profile ${AWS_PROFILE} \
  --query 'Item.configKey.S' \
  --output text \
  --no-cli-pager 2>/dev/null || echo "None")

if [ "$EXISTING" = "None" ]; then
  GAME_END_DISPLAY=$(python3 -c "from datetime import datetime; print(datetime.fromtimestamp(${GAME_END_EPOCH}).strftime('%Y-%m-%d %H:%M %Z'))")
  echo "  Setting game end time: ${GAME_END_DISPLAY} (1 week from now)"
  aws dynamodb put-item \
    --table-name "${CONFIG_TABLE}" \
    --item "{\"configKey\": {\"S\": \"game_end_time\"}, \"value\": {\"N\": \"${GAME_END_EPOCH}\"}}" \
    --region ${REGION} \
    --profile ${AWS_PROFILE} \
    --no-cli-pager > /dev/null
  echo "  ✓ Game config seeded"
else
  echo "  Game config already exists — skipping (update via DynamoDB to change)"
fi

# Patch frontend for no-custom-domain deployments
# If the HTTP API URL contains 'execute-api', there's no custom domain — patch the fallback URLs
if echo "${HTTP_API_URL}" | grep -q "execute-api"; then
  echo "No custom domain detected — patching frontend/app.js with API Gateway URLs..."
  cp frontend/app.js frontend/app.js.bak

  sed -i.tmp \
    "s|IS_CUSTOM_DOMAIN ? \`https://api\.\${CURRENT_HOST}\` : ''|IS_CUSTOM_DOMAIN ? \`https://api.\${CURRENT_HOST}\` : '${HTTP_API_URL}'|" \
    frontend/app.js
  sed -i.tmp \
    "s|IS_CUSTOM_DOMAIN ? \`wss://ws\.\${CURRENT_HOST}\` : ''|IS_CUSTOM_DOMAIN ? \`wss://ws.\${CURRENT_HOST}\` : '${WS_API_URL}'|" \
    frontend/app.js
  rm -f frontend/app.js.tmp

  if grep -q "${HTTP_API_URL}" frontend/app.js && grep -q "${WS_API_URL}" frontend/app.js; then
    echo "✓ app.js patched successfully"
  else
    echo "❌ Patch verification failed — restoring original app.js"
    mv frontend/app.js.bak frontend/app.js
    exit 1
  fi
fi

# Upload frontend to S3
echo "Uploading frontend to S3..."
aws s3 sync frontend/ s3://${BUCKET_NAME}/ \
  --exclude "*.bak" \
  --exclude "*.tmp" \
  --region ${REGION} \
  --profile ${AWS_PROFILE} \
  --no-cli-pager

# Restore original app.js if it was patched (keep source clean)
if [ -f frontend/app.js.bak ]; then
  echo "Restoring original app.js..."
  mv frontend/app.js.bak frontend/app.js
fi

# Invalidate CloudFront cache
DISTRIBUTION_ID=$(aws cloudfront list-distributions \
  --query "DistributionList.Items[?Origins.Items[0].DomainName=='${BUCKET_NAME}.s3.${REGION}.amazonaws.com'].Id" \
  --output text \
  --profile ${AWS_PROFILE} \
  --no-cli-pager)

if [ -n "$DISTRIBUTION_ID" ] && [ "$DISTRIBUTION_ID" != "None" ]; then
  echo "Invalidating CloudFront cache..."
  aws cloudfront create-invalidation \
    --distribution-id ${DISTRIBUTION_ID} \
    --paths "/*" \
    --profile ${AWS_PROFILE} \
    --no-cli-pager
fi

echo ""
echo "✅ Deployment complete!"
echo "🎅 Visit: ${CLOUDFRONT_URL}"
echo ""

# Cleanup temp files
echo "Cleaning up temporary files..."
rm -f temp/get_leaderboard.zip
rm -f temp/score_update.zip
rm -f temp/websocket_handler.zip
rm -f temp/check_name.zip
rm -f temp/check_admin.zip
rm -f temp/get_leaderboard_state.zip
rm -f temp/get_config.zip
rm -f temp/change_name.zip
rm -f temp/get_player_score.zip
echo "✓ Cleanup complete"

echo "Done!"

