#!/bin/bash
set -e

# Get the directory where the script is located
SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
cd "$SCRIPT_DIR"

ENVIRONMENT=${1:-production}
INSTANCE_NAME=${2:-hohohold-my-beer}
STACK_NAME="${INSTANCE_NAME}-${ENVIRONMENT}"
REGION=${AWS_REGION:-ap-southeast-1}
AWS_PROFILE=${AWS_PROFILE:-"mannylee+sandbox-Admin"}

echo "Deploying ${INSTANCE_NAME} to ${ENVIRONMENT}..."
echo "Working directory: $(pwd)"
echo "AWS Profile: ${AWS_PROFILE}"

# Create temp directory
mkdir -p temp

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
cd ../..

# Deploy CloudFormation stack
echo "Deploying CloudFormation stack..."
aws cloudformation deploy \
  --template-file infrastructure/cloudformation.yaml \
  --stack-name ${STACK_NAME} \
  --parameter-overrides Environment=${ENVIRONMENT} InstanceName=${INSTANCE_NAME} \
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

echo "✓ Lambda functions updated"

# Upload frontend to S3
echo "Uploading frontend to S3..."
aws s3 sync frontend/ s3://${BUCKET_NAME}/ \
  --exclude "*.bak" \
  --region ${REGION} \
  --profile ${AWS_PROFILE} \
  --no-cli-pager

# Invalidate CloudFront cache
DISTRIBUTION_ID=$(aws cloudfront list-distributions \
  --query "DistributionList.Items[?Origins.Items[0].DomainName=='${BUCKET_NAME}.s3.${REGION}.amazonaws.com'].Id" \
  --output text \
  --profile ${AWS_PROFILE} \
  --no-cli-pager)

if [ -n "$DISTRIBUTION_ID" ]; then
  echo "Invalidating CloudFront cache..."
  aws cloudfront create-invalidation \
    --distribution-id ${DISTRIBUTION_ID} \
    --paths "/*" \
    --profile ${AWS_PROFILE} \
    --no-cli-pager
fi

echo ""
echo "✅ Deployment complete!"
echo "🎅 Visit: https://${CLOUDFRONT_URL}"
echo "🎮 Game ends: December 24, 2025 at 19:00 UTC+8"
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
echo "✓ Cleanup complete"

echo "Done!"

