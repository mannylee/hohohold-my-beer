#!/bin/bash

# Analyse Active Connections and Players
# Quick summary of game state

set -e

STACK_NAME="hohohold-my-beer-production"
REGION="ap-southeast-1"
AWS_PROFILE="mannylee+sandbox-Admin"
SCORES_TABLE="hohohold-my-beer-scores-production"
CONNECTIONS_TABLE="hohohold-my-beer-connections-production"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

echo -e "${BLUE}🎮 Hohohold My Beer - Game Analysis${NC}"
echo ""

# Get top 5 players by score
echo -e "${YELLOW}🏆 Top 5 Players by Score${NC}"
echo ""
aws dynamodb scan --table-name $SCORES_TABLE --region $REGION --profile $AWS_PROFILE --no-cli-pager --output json | jq -r '.Items | sort_by(.score.N | tonumber) | reverse | .[:5] | .[] | [.playerName.S, .score.N] | @tsv' | awk '{printf "  %d. %-20s %8s points\n", NR, $1, $2}'
echo ""

# Active connections section
echo -e "${YELLOW}👥 Active Connections${NC}"
echo ""

# Get data
CONNECTIONS=$(aws dynamodb scan --table-name $CONNECTIONS_TABLE --region $REGION --profile $AWS_PROFILE --no-cli-pager --output json)
SCORES=$(aws dynamodb scan --table-name $SCORES_TABLE --region $REGION --profile $AWS_PROFILE --no-cli-pager --output json)

# Create temp directory
mkdir -p temp

# Build combined data
echo "$CONNECTIONS" | jq -r '.Items[] | select(.playerId.S != null) | [.playerId.S, (.isHolding.BOOL | tostring), .timestamp.N, (.sourceIp.S // "unknown")] | @tsv' > temp/conn_raw.txt

if [ -s temp/conn_raw.txt ]; then
    # Header
    printf "  %-20s %8s  %-12s  %-10s  %-15s\n" "Name" "Score" "Status" "Last" "IP"
    echo "  ──────────────────────────────────────────────────────────────────"
    
    # Process each connection
    while IFS=$'\t' read -r player_id holding timestamp ip; do
        # Look up score
        score_data=$(echo "$SCORES" | jq -r --arg pid "$player_id" '.Items[] | select(.playerId.S == $pid) | [.playerName.S, .score.N] | @tsv')
        
        if [ -n "$score_data" ]; then
            name=$(echo "$score_data" | cut -f1)
            score=$(echo "$score_data" | cut -f2)
            
            # Format time
            time_str=$(date -r "$timestamp" +"%H:%M:%S" 2>/dev/null || echo "??:??:??")
            
            # Format status with emoji (fixed width)
            if [ "$holding" = "true" ]; then
                status="🟢 HOLDING "
            else
                status="⚪ idle    "
            fi
            
            # Truncate long values
            name_display=$(printf "%-20.20s" "$name")
            ip_display=$(printf "%-15.15s" "$ip")
            
            # Output with score for sorting
            echo "$score|$name_display|$status|$time_str|$ip_display"
        fi
    done < temp/conn_raw.txt | sort -t'|' -k1 -rn | while IFS='|' read -r score name status time ip; do
        printf "  %-20s %8s  %-12s  %-10s  %-15s\n" "$name" "$score" "$status" "$time" "$ip"
    done
else
    echo "  No active connections"
fi

echo ""

# Security checks
echo -e "${YELLOW}🔒 Security Checks${NC}"
echo ""

# Check for multiple connections from same IP
echo -e "  ${CYAN}Multiple Connections per IP:${NC}"
MULTI_IP=$(echo "$CONNECTIONS" | jq -r '.Items[].sourceIp.S' | grep -v "^null$" | sort | uniq -c | sort -rn | awk '$1 > 1 {print "    " $1 " connections from " $2}')
if [ -z "$MULTI_IP" ]; then
    echo -e "    ${GREEN}✓ No suspicious patterns${NC}"
else
    echo "$MULTI_IP"
fi

echo ""

# SantaHohoho check
echo -e "  ${CYAN}SantaHohoho Check:${NC}"
SANTA_PLAYERS=$(echo "$SCORES" | jq -r '.Items[] | select(.playerName.S | test("(?i)santahohoho")) | [.playerName.S, .score.N] | @tsv')
SANTA_COUNT=$(echo "$SANTA_PLAYERS" | grep -c . 2>/dev/null || echo "0")

if [ "$SANTA_COUNT" -gt 0 ]; then
    echo -e "    ${RED}⚠️  Found $SANTA_COUNT duplicate accounts${NC}"
    echo "$SANTA_PLAYERS" | awk '{printf "      %s: %s points\n", $1, $2}'
else
    echo -e "    ${GREEN}✓ No duplicates found${NC}"
fi

echo ""
echo -e "${GREEN}✅ Analysis complete${NC}"
