import json
import boto3
import os
from datetime import datetime

dynamodb = boto3.resource('dynamodb')
config_table = dynamodb.Table(os.environ['CONFIG_TABLE'])

# Default configuration values
DEFAULTS = {
    'game_end_time': datetime(2025, 12, 24, 11, 0, 0).timestamp(),  # Dec 24, 2025 19:00 UTC+8 (11:00 UTC)
    'leaderboard_visible': True
}

def lambda_handler(event, context):
    """
    Get all game configuration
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
        config = {}
        
        # Get config values from DynamoDB
        for key, default_value in DEFAULTS.items():
            try:
                response = config_table.get_item(Key={'configKey': key})
                if 'Item' in response:
                    config[key] = response['Item'].get('value', default_value)
                else:
                    config[key] = default_value
            except:
                config[key] = default_value
        
        # Calculate leaderboard_hide_time dynamically (3 hours before game end)
        game_end_time = config['game_end_time']
        leaderboard_hide_time = game_end_time - (3 * 60 * 60)  # 3 hours in seconds
        
        # Convert timestamps to milliseconds for JavaScript
        config['game_end_time'] = int(config['game_end_time'] * 1000)
        config['leaderboard_hide_time'] = int(leaderboard_hide_time * 1000)
        
        return {
            'statusCode': 200,
            'headers': {
                'Content-Type': 'application/json',
                'Access-Control-Allow-Origin': '*',
                'Access-Control-Allow-Methods': 'GET, OPTIONS',
                'Access-Control-Allow-Headers': 'Content-Type'
            },
            'body': json.dumps(config)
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
                'error': str(e),
                'game_end_time': int(DEFAULTS['game_end_time'] * 1000),
                'leaderboard_hide_time': int((DEFAULTS['game_end_time'] - 3 * 60 * 60) * 1000),
                'leaderboard_visible': DEFAULTS['leaderboard_visible']
            })
        }
