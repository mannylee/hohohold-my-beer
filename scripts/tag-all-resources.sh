#!/bin/bash
# Tag all resources for hohohold-my-beer project
# This script ONLY ADDS tags, does not modify or delete resources

set -e

PROFILE="mannylee+sandbox-Admin"
REGION="ap-southeast-1"
ACCOUNT_ID="471112845673"

# Common tags
PROJECT="hohohold-my-beer"
ENVIRONMENT="production"
OWNER="mannylee"
COST_CENTER="sandbox"
MANAGED_BY="cloudformation"
AUTO_DELETE="no"

echo "🏷️  Tagging Resources for Hohohold My Beer"
echo "============================================"
echo "⚠️  This script only ADDS tags, no resources will be modified or deleted"
echo ""

# Tag Lambda Functions
echo "📦 Tagging Lambda functions..."
LAMBDA_FUNCTIONS=(
  "hohohold-my-beer-websocket-production"
  "hohohold-my-beer-change-name-production"
  "hohohold-my-beer-player-score-production"
  "hohohold-my-beer-score-production"
  "hohohold-my-beer-leaderboard-production"
)

for func in "${LAMBDA_FUNCTIONS[@]}"; do
  echo "  - Tagging $func"
  aws lambda tag-resource \
    --resource "arn:aws:lambda:${REGION}:${ACCOUNT_ID}:function:${func}" \
    --tags "Project=${PROJECT},Environment=${ENVIRONMENT},Owner=${OWNER},CostCenter=${COST_CENTER},ManagedBy=${MANAGED_BY},auto-delete=${AUTO_DELETE},Application=backend,Service=lambda" \
    --profile ${PROFILE} \
    --region ${REGION} \
    --no-cli-pager 2>&1 | grep -v "Unknown options" || echo "    ✅ Tagged"
done

# Tag DynamoDB Tables
echo ""
echo "🗄️  Tagging DynamoDB tables..."
DYNAMODB_TABLES=(
  "hohohold-my-beer-scores-production"
  "hohohold-my-beer-connections-production"
)

for table in "${DYNAMODB_TABLES[@]}"; do
  echo "  - Tagging $table"
  aws dynamodb tag-resource \
    --resource-arn "arn:aws:dynamodb:${REGION}:${ACCOUNT_ID}:table/${table}" \
    --tags \
      Key=Project,Value=${PROJECT} \
      Key=Environment,Value=${ENVIRONMENT} \
      Key=Owner,Value=${OWNER} \
      Key=CostCenter,Value=${COST_CENTER} \
      Key=ManagedBy,Value=${MANAGED_BY} \
      Key=auto-delete,Value=${AUTO_DELETE} \
      Key=Application,Value=database \
      Key=Service,Value=dynamodb \
    --profile ${PROFILE} \
    --region ${REGION} \
    --no-cli-pager && echo "    ✅ Tagged" || echo "    ⚠️  Already tagged or error"
done

# Tag S3 Bucket
echo ""
echo "🪣 Tagging S3 bucket..."
BUCKET_NAME="hohohold-my-beer-frontend-${ACCOUNT_ID}-${ENVIRONMENT}"

aws s3api put-bucket-tagging \
  --bucket ${BUCKET_NAME} \
  --tagging "TagSet=[{Key=Project,Value=${PROJECT}},{Key=Environment,Value=${ENVIRONMENT}},{Key=Owner,Value=${OWNER}},{Key=CostCenter,Value=${COST_CENTER}},{Key=ManagedBy,Value=${MANAGED_BY}},{Key=auto-delete,Value=${AUTO_DELETE}},{Key=Application,Value=frontend},{Key=Service,Value=s3}]" \
  --profile ${PROFILE} \
  --region ${REGION} \
  --no-cli-pager && echo "  ✅ Tagged" || echo "  ⚠️  Error (may have system tags)"

# Tag CloudFront Distribution
echo ""
echo "🌐 Tagging CloudFront distribution..."
DISTRIBUTION_ID="E3KP3TH8LQMX7V"

aws cloudfront tag-resource \
  --resource "arn:aws:cloudfront::${ACCOUNT_ID}:distribution/${DISTRIBUTION_ID}" \
  --tags "Items=[{Key=Project,Value=${PROJECT}},{Key=Environment,Value=${ENVIRONMENT}},{Key=Owner,Value=${OWNER}},{Key=CostCenter,Value=${COST_CENTER}},{Key=ManagedBy,Value=${MANAGED_BY}},{Key=auto-delete,Value=${AUTO_DELETE}},{Key=Application,Value=frontend},{Key=Service,Value=cloudfront}]" \
  --profile ${PROFILE} \
  --no-cli-pager && echo "  ✅ Tagged" || echo "  ⚠️  Already tagged or error"

# Tag API Gateway APIs
echo ""
echo "🔌 Tagging API Gateway APIs..."
API_IDS=(
  "aagsram1t7:hohohold-my-beer-ws-production"
  "t5dzluqh7e:hohohold-my-beer-http-production"
)

for api_info in "${API_IDS[@]}"; do
  IFS=':' read -r api_id api_name <<< "$api_info"
  echo "  - Tagging $api_name ($api_id)"
  aws apigatewayv2 tag-resource \
    --resource-arn "arn:aws:apigateway:${REGION}::/apis/${api_id}" \
    --tags "Project=${PROJECT},Environment=${ENVIRONMENT},Owner=${OWNER},CostCenter=${COST_CENTER},ManagedBy=${MANAGED_BY},auto-delete=${AUTO_DELETE},Application=backend,Service=apigateway" \
    --profile ${PROFILE} \
    --region ${REGION} \
    --no-cli-pager && echo "    ✅ Tagged" || echo "    ⚠️  Already tagged or error"
done

echo ""
echo "✅ Tagging complete!"
echo ""
echo "Verify tags:"
echo "  aws resourcegroupstaggingapi get-resources --tag-filters Key=Project,Values=${PROJECT} Key=auto-delete,Values=${AUTO_DELETE} --profile ${PROFILE} --region ${REGION} --no-cli-pager"
