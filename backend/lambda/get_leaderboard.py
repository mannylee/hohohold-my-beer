import json
import boto3
import os
from decimal import Decimal
from datetime import datetime

dynamodb = boto3.resource('dynamodb')
scores_table = dynamodb.Table(os.environ['SCORES_TABLE'])
config_table = dynamodb.Table(os.environ['CONFIG_TABLE'])

# Default game end time (fallback if DynamoDB read fails)
DEFAULT_GAME_END_TIME = datetime(2026, 1, 1, 2, 26, 40).timestamp()

def get_leaderboard_hide_time():
    """
    Get leaderboard hide time from DynamoDB (3 hours before game end)
    """
    try:
        response = config_table.get_item(Key={'configKey': 'game_end_time'})
        if 'Item' in response:
            game_end_time = float(response['Item'].get('value', DEFAULT_GAME_END_TIME))
        else:
            game_end_time = DEFAULT_GAME_END_TIME
        
        # Calculate leaderboard hide time (3 hours before game end)
        return game_end_time - (3 * 60 * 60)
    except Exception as e:
        print(f"Error reading config from DynamoDB: {str(e)}")
        return DEFAULT_GAME_END_TIME - (3 * 60 * 60)

def lambda_handler(event, context):
    """
    Get current leaderboard
    """
    
    # Handle OPTIONS preflight request
    if event.get('requestContext', {}).get('http', {}).get('method') == 'OPTIONS':
        return {
            'statusCode': 200,
            'headers': {
                'Access-Control-Allow-Origin': '*',
                'Access-Control-Allow-Methods': 'GET, OPTIONS',
                'Access-Control-Allow-Headers': 'Content-Type',
                'Access-Control-Max-Age': '86400'
            },
            'body': ''
        }
    
    try:
        current_time = datetime.now().timestamp()
        leaderboard_hide_time = get_leaderboard_hide_time()
        leaderboard_hidden = current_time >= leaderboard_hide_time
        
        response = scores_table.scan()
        items = response.get('Items', [])
        
        # Filter out players with 0 scores
        items_with_scores = [item for item in items if int(item.get('score', 0)) > 0]
        
        # Sort by score descending and take top 100
        leaderboard = sorted(items_with_scores, key=lambda x: int(x.get('score', 0)), reverse=True)[:100]
        
        # Add ranks only if leaderboard is not hidden
        if not leaderboard_hidden:
            for i, entry in enumerate(leaderboard):
                entry['rank'] = i + 1
        else:
            # Remove rank information when leaderboard is hidden
            for entry in leaderboard:
                if 'rank' in entry:
                    del entry['rank']
        
        return {
            'statusCode': 200,
            'headers': {
                'Content-Type': 'application/json',
                'Access-Control-Allow-Origin': '*',
                'Access-Control-Allow-Methods': 'GET, OPTIONS',
                'Access-Control-Allow-Headers': 'Content-Type'
            },
            'body': json.dumps({
                'leaderboard': leaderboard,
                'leaderboardHidden': leaderboard_hidden
            }, default=decimal_default)
        }
        
    except Exception as e:
        print(f"Error: {str(e)}")
        return {
            'statusCode': 500,
            'headers': {
                'Content-Type': 'application/json',
                'Access-Control-Allow-Origin': '*'
            },
            'body': json.dumps({
                'error': str(e)
            })
        }

def decimal_default(obj):
    if isinstance(obj, Decimal):
        return int(obj)
    raise TypeError
