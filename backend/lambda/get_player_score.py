import json
import boto3
import os
from decimal import Decimal

dynamodb = boto3.resource('dynamodb')
scores_table = dynamodb.Table(os.environ['SCORES_TABLE'])

def lambda_handler(event, context):
    """
    Get a specific player's score from DynamoDB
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
        # Get playerId from query parameters
        query_params = event.get('queryStringParameters', {}) or {}
        player_id = query_params.get('playerId')
        
        if not player_id:
            return {
                'statusCode': 400,
                'headers': {
                    'Content-Type': 'application/json',
                    'Access-Control-Allow-Origin': '*'
                },
                'body': json.dumps({
                    'error': 'Missing playerId parameter'
                })
            }
        
        # Get player score from DynamoDB
        response = scores_table.get_item(Key={'playerId': player_id})
        
        if 'Item' in response:
            item = response['Item']
            return {
                'statusCode': 200,
                'headers': {
                    'Content-Type': 'application/json',
                    'Access-Control-Allow-Origin': '*',
                    'Access-Control-Allow-Methods': 'GET, OPTIONS',
                    'Access-Control-Allow-Headers': 'Content-Type'
                },
                'body': json.dumps({
                    'playerId': item.get('playerId'),
                    'playerName': item.get('playerName'),
                    'score': int(item.get('score', 0)),
                    'lastUpdated': int(item.get('lastUpdated', 0))
                })
            }
        else:
            # Player not found in DynamoDB
            return {
                'statusCode': 200,
                'headers': {
                    'Content-Type': 'application/json',
                    'Access-Control-Allow-Origin': '*'
                },
                'body': json.dumps({
                    'playerId': player_id,
                    'score': 0,
                    'exists': False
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
                'error': str(e)
            })
        }

def decimal_default(obj):
    if isinstance(obj, Decimal):
        return int(obj)
    raise TypeError
