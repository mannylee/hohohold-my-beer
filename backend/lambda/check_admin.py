import json
import boto3
import os
import hashlib

dynamodb = boto3.resource('dynamodb')
scores_table = dynamodb.Table(os.environ['SCORES_TABLE'])

def lambda_handler(event, context):
    """
    Check if a player is an admin
    """
    
    # Handle OPTIONS preflight request
    if event.get('requestContext', {}).get('http', {}).get('method') == 'OPTIONS':
        return {
            'statusCode': 200,
            'headers': {
                'Access-Control-Allow-Origin': '*',
                'Access-Control-Allow-Methods': 'POST, OPTIONS',
                'Access-Control-Allow-Headers': 'Content-Type',
                'Access-Control-Max-Age': '86400'
            },
            'body': ''
        }
    
    try:
        body = json.loads(event.get('body', '{}'))
        player_id = body.get('playerId')
        player_token = body.get('playerToken')
        
        if not player_id or not player_token:
            return {
                'statusCode': 400,
                'headers': {
                    'Content-Type': 'application/json',
                    'Access-Control-Allow-Origin': '*'
                },
                'body': json.dumps({
                    'isAdmin': False,
                    'error': 'Missing required fields'
                })
            }
        
        # Get player record
        response = scores_table.get_item(Key={'playerId': player_id})
        
        if 'Item' not in response:
            return {
                'statusCode': 404,
                'headers': {
                    'Content-Type': 'application/json',
                    'Access-Control-Allow-Origin': '*'
                },
                'body': json.dumps({
                    'isAdmin': False,
                    'error': 'Player not found'
                })
            }
        
        player = response['Item']
        
        # Verify token
        stored_token_hash = player.get('tokenHash')
        if stored_token_hash != hashlib.sha256(player_token.encode()).hexdigest():
            return {
                'statusCode': 403,
                'headers': {
                    'Content-Type': 'application/json',
                    'Access-Control-Allow-Origin': '*'
                },
                'body': json.dumps({
                    'isAdmin': False,
                    'error': 'Invalid token'
                })
            }
        
        # Check if player is admin
        is_admin = player.get('isAdmin', False)
        
        return {
            'statusCode': 200,
            'headers': {
                'Content-Type': 'application/json',
                'Access-Control-Allow-Origin': '*',
                'Access-Control-Allow-Methods': 'POST, OPTIONS',
                'Access-Control-Allow-Headers': 'Content-Type'
            },
            'body': json.dumps({
                'isAdmin': is_admin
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
                'isAdmin': False,
                'error': 'Server error'
            })
        }
