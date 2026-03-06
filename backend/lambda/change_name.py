import json
import boto3
import os
from decimal import Decimal
import hashlib
from datetime import datetime

dynamodb = boto3.resource('dynamodb')
scores_table = dynamodb.Table(os.environ['SCORES_TABLE'])

def lambda_handler(event, context):
    """
    Change player name with uniqueness validation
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
        new_name = body.get('newName', '').strip()
        
        if not player_id or not player_token or not new_name:
            return {
                'statusCode': 400,
                'headers': {
                    'Content-Type': 'application/json',
                    'Access-Control-Allow-Origin': '*'
                },
                'body': json.dumps({
                    'success': False,
                    'error': 'Missing required fields'
                })
            }
        
        # Validate new name format
        if len(new_name) < 2 or len(new_name) > 20:
            return {
                'statusCode': 400,
                'headers': {
                    'Content-Type': 'application/json',
                    'Access-Control-Allow-Origin': '*'
                },
                'body': json.dumps({
                    'success': False,
                    'error': 'Name must be 2-20 characters'
                })
            }
        
        import re
        if not re.match(r'^[a-zA-Z0-9_-]+$', new_name):
            return {
                'statusCode': 400,
                'headers': {
                    'Content-Type': 'application/json',
                    'Access-Control-Allow-Origin': '*'
                },
                'body': json.dumps({
                    'success': False,
                    'error': 'Only letters, numbers, _ and - allowed'
                })
            }
        
        # Get current player data
        response = scores_table.get_item(Key={'playerId': player_id})
        
        if 'Item' not in response:
            return {
                'statusCode': 404,
                'headers': {
                    'Content-Type': 'application/json',
                    'Access-Control-Allow-Origin': '*'
                },
                'body': json.dumps({
                    'success': False,
                    'error': 'Player not found'
                })
            }
        
        # Verify token
        stored_token_hash = response['Item'].get('tokenHash')
        if stored_token_hash != hashlib.sha256(player_token.encode()).hexdigest():
            return {
                'statusCode': 403,
                'headers': {
                    'Content-Type': 'application/json',
                    'Access-Control-Allow-Origin': '*'
                },
                'body': json.dumps({
                    'success': False,
                    'error': 'Invalid token'
                })
            }
        
        # Check if name is already taken by another player (case-insensitive)
        scan_response = scores_table.scan()
        
        for item in scan_response.get('Items', []):
            # Skip if it's the same player
            if item['playerId'] == player_id:
                continue
            # Check case-insensitive match
            if item.get('playerName', '').lower() == new_name.lower():
                # Log name conflict attempt
                print(f"🚫 NAME CONFLICT - NAME CHANGE ATTEMPT 🚫")
                print(f"  Event: CHANGE_NAME_CONFLICT")
                print(f"  Player ID: {player_id}")
                print(f"  Current Name: {response['Item'].get('playerName')}")
                print(f"  Attempted New Name: {new_name}")
                print(f"  Conflicting Name: {item.get('playerName')}")
                print(f"  Conflicting Player ID: {item.get('playerId')}")
                print(f"  Timestamp: {datetime.now().isoformat()}")
                
                return {
                    'statusCode': 409,
                    'headers': {
                        'Content-Type': 'application/json',
                        'Access-Control-Allow-Origin': '*'
                    },
                    'body': json.dumps({
                        'success': False,
                        'error': 'Name already taken'
                    })
                }
        
        # Update player name
        scores_table.update_item(
            Key={'playerId': player_id},
            UpdateExpression='SET playerName = :name',
            ExpressionAttributeValues={':name': new_name}
        )
        
        return {
            'statusCode': 200,
            'headers': {
                'Content-Type': 'application/json',
                'Access-Control-Allow-Origin': '*',
                'Access-Control-Allow-Methods': 'POST, OPTIONS',
                'Access-Control-Allow-Headers': 'Content-Type'
            },
            'body': json.dumps({
                'success': True,
                'newName': new_name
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
                'success': False,
                'error': str(e)
            })
        }
