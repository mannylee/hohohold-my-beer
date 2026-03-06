import json
import boto3
import os

dynamodb = boto3.resource('dynamodb')
config_table = dynamodb.Table(os.environ['CONFIG_TABLE'])

def lambda_handler(event, context):
    """
    Get current leaderboard visibility state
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
        # Get leaderboard visibility state from config table
        response = config_table.get_item(Key={'configKey': 'leaderboard_visible'})
        
        if 'Item' in response:
            visible = response['Item'].get('value', True)
        else:
            # Default: visible
            visible = True
        
        return {
            'statusCode': 200,
            'headers': {
                'Content-Type': 'application/json',
                'Access-Control-Allow-Origin': '*',
                'Access-Control-Allow-Methods': 'GET, OPTIONS',
                'Access-Control-Allow-Headers': 'Content-Type'
            },
            'body': json.dumps({
                'visible': visible
            })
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
                'visible': True,  # Default to visible on error
                'error': str(e)
            })
        }
