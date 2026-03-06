#!/bin/bash

# Set a player as admin in the scores table

set -e

STACK_NAME="hohohold-my-beer-production"
REGION="ap-southeast-1"
AWS_PROFILE="mannylee+sandbox-Admin"
SCORES_TABLE="hohohold-my-beer-scores-production"

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

PLAYER_ID=${1:-player_1766474351456_wq41yut4h}

echo -e "${BLUE}🔑 Setting Admin Status${NC}"
echo ""
echo "Player ID: $PLAYER_ID"
echo ""

# Update player record to set isAdmin=true
aws dynamodb update-item --table-name $SCORES_TABLE --key "{\"playerId\":{\"S\":\"$PLAYER_ID\"}}" --update-expression "SET isAdmin = :true" --expression-attribute-values "{\":true\":{\"BOOL\":true}}" --region $REGION --profile $AWS_PROFILE --no-cli-pager

echo -e "${GREEN}✅ Admin status set!${NC}"
echo ""
echo "Player $PLAYER_ID is now an admin."
echo "They will see admin controls when they reload the page."
