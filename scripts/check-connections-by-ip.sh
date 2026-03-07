#!/bin/bash

# Check WebSocket Connections by IP Address
# Usage: ./check-connections-by-ip.sh [ip-address]

set -e

STACK_NAME="hohohold-my-beer-production"
REGION="ap-southeast-1"
AWS_PROFILE="mannylee+sandbox-Admin"
TABLE_NAME="hohohold-my-beer-connections-production"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

if [ -z "$1" ]; then
    echo -e "${BLUE}🔍 Checking All Active Connections${NC}"
    echo ""
    
    # Scan all connections
    aws dynamodb scan --table-name $TABLE_NAME --region $REGION --profile $AWS_PROFILE --no-cli-pager --output json | jq -r '.Items[] | "IP: \(.sourceIp.S // "unknown") | Player: \(.playerId.S // "none") | Holding: \(.isHolding.BOOL // false) | Connected: \(.timestamp.N)"' | while read line; do
        echo "  $line"
    done
    
    echo ""
    echo -e "${YELLOW}📊 Summary by IP${NC}"
    aws dynamodb scan --table-name $TABLE_NAME --region $REGION --profile $AWS_PROFILE --no-cli-pager --output json | jq -r '.Items[].sourceIp.S // "unknown"' | sort | uniq -c | sort -rn
    
else
    IP_ADDRESS=$1
    echo -e "${BLUE}🔍 Checking Connections from IP: $IP_ADDRESS${NC}"
    echo ""
    
    # Query connections from specific IP
    CONNECTIONS=$(aws dynamodb scan --table-name $TABLE_NAME --filter-expression "sourceIp = :ip" --expression-attribute-values "{\":ip\":{\"S\":\"$IP_ADDRESS\"}}" --region $REGION --profile $AWS_PROFILE --no-cli-pager --output json)
    
    COUNT=$(echo "$CONNECTIONS" | jq '.Items | length')
    
    if [ "$COUNT" -eq 0 ]; then
        echo -e "   ${GREEN}No active connections from this IP${NC}"
    else
        echo -e "   ${RED}Found $COUNT active connection(s)${NC}"
        echo ""
        echo "$CONNECTIONS" | jq -r '.Items[] | "  Connection ID: \(.connectionId.S)\n  Player ID: \(.playerId.S // "none")\n  Holding: \(.isHolding.BOOL // false)\n  Timestamp: \(.timestamp.N)\n"'
    fi
fi

echo ""
echo -e "${GREEN}✅ Check complete${NC}"
