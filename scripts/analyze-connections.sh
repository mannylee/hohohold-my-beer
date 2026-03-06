#!/bin/bash
#
# Analyze WebSocket connections and cross-check with player scores
#
# This script:
# 1. Scans the connections DynamoDB table
# 2. Scans the scores DynamoDB table
# 3. Cross-references players and checks for suspicious patterns
#

set -e

# Configuration
PROFILE="${AWS_PROFILE:-mannylee+sandbox-Admin}"
REGION="${AWS_REGION:-ap-southeast-1}"
CONNECTIONS_TABLE="hohohold-my-beer-connections-production"
SCORES_TABLE="hohohold-my-beer-scores-production"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

echo "================================================================================"
echo "                    WEBSOCKET CONNECTIONS ANALYSIS"
echo "================================================================================"
echo ""
echo "Fetching data from DynamoDB..."

# Fetch connections data
CONNECTIONS_JSON=$(aws dynamodb scan \
    --table-name "$CONNECTIONS_TABLE" \
    --region "$REGION" \
    --profile "$PROFILE" \
    --no-cli-pager \
    --output json)

# Fetch scores data
SCORES_JSON=$(aws dynamodb scan \
    --table-name "$SCORES_TABLE" \
    --region "$REGION" \
    --profile "$PROFILE" \
    --no-cli-pager \
    --output json)

# Count connections
TOTAL_CONNECTIONS=$(echo "$CONNECTIONS_JSON" | jq '.Items | length')
CURRENT_TIME=$(date +%s)
ANALYSIS_TIME=$(date '+%Y-%m-%d %H:%M:%S UTC')

echo "Total Active Connections: $TOTAL_CONNECTIONS"
echo "Analysis Time: $ANALYSIS_TIME"
echo ""
echo "================================================================================"
echo ""

# Initialize counters
HOLDING_COUNT=0
NOT_HOLDING_COUNT=0
NO_PLAYER_COUNT=0

echo "CONNECTION DETAILS:"
echo ""

# Process each connection
CONNECTION_NUM=1
echo "$CONNECTIONS_JSON" | jq -c '.Items[]' | while read -r conn; do
    # Extract connection details
    CONN_ID=$(echo "$conn" | jq -r '.connectionId.S')
    IS_HOLDING=$(echo "$conn" | jq -r '.isHolding.BOOL')
    TIMESTAMP=$(echo "$conn" | jq -r '.timestamp.N')
    TTL=$(echo "$conn" | jq -r '.ttl.N')
    
    # Check if playerId is NULL
    PLAYER_ID_NULL=$(echo "$conn" | jq -r '.playerId.NULL // false')
    
    if [ "$PLAYER_ID_NULL" = "true" ]; then
        PLAYER_NAME="Anonymous (not logged in)"
        PLAYER_ID="N/A"
        SCORE="0"
        NO_PLAYER_COUNT=$((NO_PLAYER_COUNT + 1))
    else
        PLAYER_ID=$(echo "$conn" | jq -r '.playerId.S')
        
        # Find player in scores table
        PLAYER_DATA=$(echo "$SCORES_JSON" | jq -r --arg pid "$PLAYER_ID" \
            '.Items[] | select(.playerId.S == $pid)')
        
        if [ -n "$PLAYER_DATA" ]; then
            PLAYER_NAME=$(echo "$PLAYER_DATA" | jq -r '.playerName.S')
            SCORE=$(echo "$PLAYER_DATA" | jq -r '.score.N')
        else
            PLAYER_NAME="Unknown"
            SCORE="0"
        fi
    fi
    
    # Update counters
    if [ "$IS_HOLDING" = "true" ]; then
        HOLDING_COUNT=$((HOLDING_COUNT + 1))
        HOLDING_STATUS="${GREEN}🟢 YES${NC}"
    else
        NOT_HOLDING_COUNT=$((NOT_HOLDING_COUNT + 1))
        HOLDING_STATUS="${RED}🔴 NO${NC}"
    fi
    
    # Calculate age
    AGE_SECONDS=$((CURRENT_TIME - TIMESTAMP))
    AGE_MINUTES=$((AGE_SECONDS / 60))
    
    # Format timestamps
    TIMESTAMP_STR=$(date -r "$TIMESTAMP" '+%Y-%m-%d %H:%M:%S' 2>/dev/null || date -d "@$TIMESTAMP" '+%Y-%m-%d %H:%M:%S')
    TTL_STR=$(date -r "$TTL" '+%Y-%m-%d %H:%M:%S' 2>/dev/null || date -d "@$TTL" '+%Y-%m-%d %H:%M:%S')
    
    # Format score with commas
    SCORE_FORMATTED=$(printf "%'d" "$SCORE" 2>/dev/null || echo "$SCORE")
    
    # Print connection details
    echo -e "${CONNECTION_NUM}. Connection ID: ${CONN_ID:0:20}..."
    echo "   Player: $PLAYER_NAME"
    if [ "$PLAYER_ID" != "N/A" ]; then
        echo "   Player ID: $PLAYER_ID"
        echo "   Score: $SCORE_FORMATTED"
    fi
    echo -e "   Is Holding: $HOLDING_STATUS"
    echo "   Last Update: $TIMESTAMP_STR ($AGE_MINUTES min ago)"
    echo "   TTL Expires: $TTL_STR"
    echo ""
    
    CONNECTION_NUM=$((CONNECTION_NUM + 1))
done

echo "================================================================================"
echo "SUMMARY:"
echo "================================================================================"
echo "Total Connections: $TOTAL_CONNECTIONS"

# Re-calculate counters (since while loop runs in subshell)
HOLDING_COUNT=$(echo "$CONNECTIONS_JSON" | jq '[.Items[] | select(.isHolding.BOOL == true)] | length')
NOT_HOLDING_COUNT=$(echo "$CONNECTIONS_JSON" | jq '[.Items[] | select(.isHolding.BOOL == false)] | length')
NO_PLAYER_COUNT=$(echo "$CONNECTIONS_JSON" | jq '[.Items[] | select(.playerId.NULL == true)] | length')

echo "  - Currently Holding: $HOLDING_COUNT"
echo "  - Not Holding: $NOT_HOLDING_COUNT"
echo "  - Anonymous (no player): $NO_PLAYER_COUNT"
echo ""

echo "================================================================================"
echo "SECURITY CHECK:"
echo "================================================================================"

# Check for multiple connections per player
SUSPICIOUS_FOUND=false

# Get all non-null player IDs
PLAYER_IDS=$(echo "$CONNECTIONS_JSON" | jq -r '.Items[] | select(.playerId.NULL != true) | .playerId.S' | sort)

# Count occurrences of each player ID
echo "$PLAYER_IDS" | uniq -c | while read -r count player_id; do
    if [ "$count" -gt 1 ]; then
        SUSPICIOUS_FOUND=true
        
        # Get player info
        PLAYER_DATA=$(echo "$SCORES_JSON" | jq -r --arg pid "$player_id" \
            '.Items[] | select(.playerId.S == $pid)')
        
        if [ -n "$PLAYER_DATA" ]; then
            PLAYER_NAME=$(echo "$PLAYER_DATA" | jq -r '.playerName.S')
            SCORE=$(echo "$PLAYER_DATA" | jq -r '.score.N')
            SCORE_FORMATTED=$(printf "%'d" "$SCORE" 2>/dev/null || echo "$SCORE")
        else
            PLAYER_NAME="Unknown"
            SCORE_FORMATTED="0"
        fi
        
        echo -e "${RED}⚠️  MULTIPLE CONNECTIONS DETECTED:${NC}"
        echo "   Player: $PLAYER_NAME"
        echo "   Player ID: $player_id"
        echo "   Connections: $count"
        echo "   Score: $SCORE_FORMATTED"
        echo ""
    fi
done

if [ "$SUSPICIOUS_FOUND" = "false" ]; then
    echo -e "${GREEN}✅ No multiple connections detected - All players have single sessions${NC}"
    echo ""
fi

echo "================================================================================"
echo "SANTAHOHOHO CHECK:"
echo "================================================================================"

# Check for SantaHohoho or similar names
SANTA_FOUND=false

echo "$CONNECTIONS_JSON" | jq -c '.Items[] | select(.playerId.NULL != true)' | while read -r conn; do
    PLAYER_ID=$(echo "$conn" | jq -r '.playerId.S')
    
    # Get player info
    PLAYER_DATA=$(echo "$SCORES_JSON" | jq -r --arg pid "$PLAYER_ID" \
        '.Items[] | select(.playerId.S == $pid)')
    
    if [ -n "$PLAYER_DATA" ]; then
        PLAYER_NAME=$(echo "$PLAYER_DATA" | jq -r '.playerName.S')
        PLAYER_NAME_LOWER=$(echo "$PLAYER_NAME" | tr '[:upper:]' '[:lower:]')
        
        if [[ "$PLAYER_NAME_LOWER" == *"santa"* ]]; then
            SANTA_FOUND=true
            SCORE=$(echo "$PLAYER_DATA" | jq -r '.score.N')
            SCORE_FORMATTED=$(printf "%'d" "$SCORE" 2>/dev/null || echo "$SCORE")
            IS_HOLDING=$(echo "$conn" | jq -r '.isHolding.BOOL')
            
            echo -e "${RED}🚨 SantaHohoho-like name detected:${NC}"
            echo "   Player: $PLAYER_NAME"
            echo "   Player ID: $PLAYER_ID"
            echo "   Score: $SCORE_FORMATTED"
            echo "   Is Holding: $IS_HOLDING"
            echo ""
        fi
    fi
done

if [ "$SANTA_FOUND" = "false" ]; then
    echo -e "${GREEN}✅ No SantaHohoho accounts currently connected${NC}"
    echo ""
fi

echo "================================================================================"
echo "ANALYSIS COMPLETE"
echo "================================================================================"
