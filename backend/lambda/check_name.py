import json
import boto3
import os
import re
from datetime import datetime

dynamodb = boto3.resource('dynamodb')
scores_table = dynamodb.Table(os.environ['SCORES_TABLE'])

def lambda_handler(event, context):
    """
    Check if a player name is available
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
        player_name = body.get('playerName', '').strip()
        
        if not player_name:
            return {
                'statusCode': 400,
                'headers': {
                    'Content-Type': 'application/json',
                    'Access-Control-Allow-Origin': '*'
                },
                'body': json.dumps({
                    'available': False,
                    'error': 'Name is required'
                })
            }
        
        # Validate name format
        if len(player_name) < 2 or len(player_name) > 20:
            return {
                'statusCode': 400,
                'headers': {
                    'Content-Type': 'application/json',
                    'Access-Control-Allow-Origin': '*'
                },
                'body': json.dumps({
                    'available': False,
                    'error': 'Name must be 2-20 characters'
                })
            }
        
        if not re.match(r'^[a-zA-Z0-9_-]+$', player_name):
            return {
                'statusCode': 400,
                'headers': {
                    'Content-Type': 'application/json',
                    'Access-Control-Allow-Origin': '*'
                },
                'body': json.dumps({
                    'available': False,
                    'error': 'Only letters, numbers, _ and - allowed'
                })
            }
        
        # Check if name already exists (case-insensitive)
        response = scores_table.scan()
        
        # Check for case-insensitive matches
        for item in response.get('Items', []):
            if item.get('playerName', '').lower() == player_name.lower():
                # Log name conflict attempt
                print(f"🚫 NAME CONFLICT - NEW PLAYER ATTEMPT 🚫")
                print(f"  Event: NEW_PLAYER_NAME_CONFLICT")
                print(f"  Attempted Name: {player_name}")
                print(f"  Existing Name: {item.get('playerName')}")
                print(f"  Existing Player ID: {item.get('playerId')}")
                print(f"  Timestamp: {datetime.now().isoformat()}")
                print(f"  Source IP: {event.get('requestContext', {}).get('http', {}).get('sourceIp', 'unknown')}")
                
                return {
                    'statusCode': 200,
                    'headers': {
                        'Content-Type': 'application/json',
                        'Access-Control-Allow-Origin': '*',
                        'Access-Control-Allow-Methods': 'POST, OPTIONS',
                        'Access-Control-Allow-Headers': 'Content-Type'
                    },
                    'body': json.dumps({
                        'available': False,
                        'error': 'Name already taken'
                    })
                }
        
        # Name is available
        return {
            'statusCode': 200,
            'headers': {
                'Content-Type': 'application/json',
                'Access-Control-Allow-Origin': '*',
                'Access-Control-Allow-Methods': 'POST, OPTIONS',
                'Access-Control-Allow-Headers': 'Content-Type'
            },
            'body': json.dumps({
                'available': True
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
                'available': False,
                'error': 'Server error'
            })
        }
