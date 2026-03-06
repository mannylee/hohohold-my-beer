import json
import boto3
import os
from decimal import Decimal
from datetime import datetime
import hashlib

dynamodb = boto3.resource('dynamodb')
scores_table = dynamodb.Table(os.environ['SCORES_TABLE'])
connections_table = dynamodb.Table(os.environ['CONNECTIONS_TABLE'])
config_table = dynamodb.Table(os.environ['CONFIG_TABLE'])

# Default game end time (fallback if DynamoDB read fails)
DEFAULT_GAME_END_TIME = datetime(2026, 1, 1, 2, 26, 40).timestamp()

# Rate limit: 1 point per 0.8 seconds (1.25 points/sec max)
RATE_LIMIT_SECONDS = 0.8

# Connection timeout: 20 minutes (1200 seconds) by default
# Can be overridden with TEST_CONNECTION_TIMEOUT_SECONDS env var for testing
CONNECTION_TIMEOUT_SECONDS = int(os.environ.get('TEST_CONNECTION_TIMEOUT_SECONDS', '1200'))

def get_game_config():
    """
    Get game configuration from DynamoDB
    Returns dict with game_end_time and leaderboard_hide_time
    """
    try:
        response = config_table.get_item(Key={'configKey': 'game_end_time'})
        if 'Item' in response:
            game_end_time = float(response['Item'].get('value', DEFAULT_GAME_END_TIME))
        else:
            game_end_time = DEFAULT_GAME_END_TIME
        
        # Calculate leaderboard hide time (3 hours before game end)
        leaderboard_hide_time = game_end_time - (3 * 60 * 60)
        
        return {
            'game_end_time': game_end_time,
            'leaderboard_hide_time': leaderboard_hide_time
        }
    except Exception as e:
        print(f"Error reading config from DynamoDB: {str(e)}")
        return {
            'game_end_time': DEFAULT_GAME_END_TIME,
            'leaderboard_hide_time': DEFAULT_GAME_END_TIME - (3 * 60 * 60)
        }

def lambda_handler(event, context):
    """
    Update player score with token validation and WebSocket verification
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
        # Get game configuration
        config = get_game_config()
        game_end_time = config['game_end_time']
        
        # Check if game has ended
        current_time = datetime.now().timestamp()
        if current_time >= game_end_time:
            return {
                'statusCode': 403,
                'headers': {
                    'Content-Type': 'application/json',
                    'Access-Control-Allow-Origin': '*'
                },
                'body': json.dumps({
                    'success': False,
                    'error': 'Game has ended'
                })
            }
        
        body = json.loads(event.get('body', '{}'))
        player_id = body.get('playerId')
        player_name = body.get('playerName')
        player_token = body.get('playerToken')
        score = int(body.get('score', 0))
        
        if not player_id or not player_name or not player_token:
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
        
        # ANTI-CHEAT: Verify player has active WebSocket connection and is holding
        connection_check = verify_active_connection(player_id)
        if not connection_check['valid']:
            # Log cheating attempt with details
            print(f"🚨 CHEAT ATTEMPT BLOCKED 🚨")
            print(f"  Player ID: {player_id}")
            print(f"  Player Name: {player_name}")
            print(f"  Attempted Score: {score}")
            print(f"  Reason: {connection_check['reason']}")
            print(f"  Timestamp: {datetime.now().isoformat()}")
            
            # Return different response based on whether it's a stale connection
            response_body = {
                'success': False,
                'error': connection_check['reason']
            }
            
            # Add stale flag if connection timed out
            if connection_check.get('stale'):
                response_body['stale'] = True
            
            return {
                'statusCode': 403,
                'headers': {
                    'Content-Type': 'application/json',
                    'Access-Control-Allow-Origin': '*'
                },
                'body': json.dumps(response_body)
            }
        
        # Validate player token
        if not validate_player_token(player_id, player_name, player_token):
            return {
                'statusCode': 403,
                'headers': {
                    'Content-Type': 'application/json',
                    'Access-Control-Allow-Origin': '*'
                },
                'body': json.dumps({
                    'success': False,
                    'error': 'Invalid player token'
                })
            }
        
        # Get existing player data
        existing = scores_table.get_item(Key={'playerId': player_id})
        
        # If this is a new player, check if name is already taken (case-insensitive)
        if 'Item' not in existing:
            name_check = scores_table.scan()
            
            # Check for case-insensitive match
            for item in name_check.get('Items', []):
                if item.get('playerName', '').lower() == player_name.lower():
                    # Log name conflict attempt
                    print(f"🚫 NAME CONFLICT - FIRST SCORE UPDATE 🚫")
                    print(f"  Event: NEW_PLAYER_SCORE_UPDATE_NAME_CONFLICT")
                    print(f"  Attempted Player ID: {player_id}")
                    print(f"  Attempted Name: {player_name}")
                    print(f"  Existing Name: {item.get('playerName')}")
                    print(f"  Existing Player ID: {item.get('playerId')}")
                    print(f"  Attempted Score: {score}")
                    print(f"  Timestamp: {datetime.now().isoformat()}")
                    
                    return {
                        'statusCode': 409,
                        'headers': {
                            'Content-Type': 'application/json',
                            'Access-Control-Allow-Origin': '*'
                        },
                        'body': json.dumps({
                            'success': False,
                            'error': 'Name already taken',
                            'nameTaken': True
                        })
                    }
            
            # NEW PLAYER: Create initial record with atomic operation
            token_hash = hash_token(player_token)
            try:
                scores_table.put_item(
                    Item={
                        'playerId': player_id,
                        'playerName': player_name,
                        'tokenHash': token_hash,
                        'score': 1,  # First point
                        'lastUpdated': int(current_time)
                    },
                    ConditionExpression='attribute_not_exists(playerId)'
                )
                final_score = 1
            except dynamodb.meta.client.exceptions.ConditionalCheckFailedException:
                # Race condition: another request created the player
                return {
                    'statusCode': 409,
                    'headers': {
                        'Content-Type': 'application/json',
                        'Access-Control-Allow-Origin': '*'
                    },
                    'body': json.dumps({
                        'success': False,
                        'error': 'Concurrent registration detected. Please try again.'
                    })
                }
        else:
            # EXISTING PLAYER: Use atomic update to prevent race conditions
            stored_token_hash = existing['Item'].get('tokenHash')
            if stored_token_hash and stored_token_hash != hash_token(player_token):
                return {
                    'statusCode': 403,
                    'headers': {
                        'Content-Type': 'application/json',
                        'Access-Control-Allow-Origin': '*'
                    },
                    'body': json.dumps({
                        'success': False,
                        'error': 'Token mismatch - possible impersonation attempt'
                    })
                }
            
            existing_score = int(existing['Item'].get('score', 0))
            last_updated = float(existing['Item'].get('lastUpdated', 0))
            
            # ATOMIC UPDATE with conditions to prevent race conditions
            try:
                response = scores_table.update_item(
                    Key={'playerId': player_id},
                    UpdateExpression='SET score = score + :inc, lastUpdated = :time',
                    ConditionExpression='score = :expected_score AND lastUpdated < :min_time',
                    ExpressionAttributeValues={
                        ':inc': 1,
                        ':time': int(current_time),
                        ':expected_score': existing_score,
                        ':min_time': int(current_time - RATE_LIMIT_SECONDS)
                    },
                    ReturnValues='ALL_NEW'
                )
                final_score = int(response['Attributes']['score'])
                
            except dynamodb.meta.client.exceptions.ConditionalCheckFailedException:
                # Condition failed - either score changed (race condition) or rate limit violated
                # Re-fetch to determine which
                current_item = scores_table.get_item(Key={'playerId': player_id})
                if 'Item' in current_item:
                    current_score = int(current_item['Item'].get('score', 0))
                    current_last_updated = float(current_item['Item'].get('lastUpdated', 0))
                    time_since_update = current_time - current_last_updated
                    
                    if time_since_update < RATE_LIMIT_SECONDS:
                        # Rate limit violation
                        print(f"⚠️ RATE LIMIT BLOCKED: {player_name} ({player_id})")
                        return {
                            'statusCode': 429,
                            'headers': {
                                'Content-Type': 'application/json',
                                'Access-Control-Allow-Origin': '*',
                                'Retry-After': str(int(RATE_LIMIT_SECONDS))
                            },
                            'body': json.dumps({
                                'success': False,
                                'error': f'Rate limit exceeded. Maximum 1 point per {RATE_LIMIT_SECONDS} seconds.',
                                'retryAfter': RATE_LIMIT_SECONDS - time_since_update
                            })
                        }
                    else:
                        # Race condition detected
                        print(f"🚨 RACE CONDITION BLOCKED: {player_name} ({player_id})")
                        print(f"  Expected score: {existing_score}, Current score: {current_score}")
                        return {
                            'statusCode': 409,
                            'headers': {
                                'Content-Type': 'application/json',
                                'Access-Control-Allow-Origin': '*'
                            },
                            'body': json.dumps({
                                'success': False,
                                'error': 'Concurrent update detected. Please try again.',
                                'currentScore': current_score
                            })
                        }
                else:
                    return {
                        'statusCode': 500,
                        'headers': {
                            'Content-Type': 'application/json',
                            'Access-Control-Allow-Origin': '*'
                        },
                        'body': json.dumps({
                            'success': False,
                            'error': 'Player record not found'
                        })
                    }
        
        # Broadcast leaderboard update
        broadcast_leaderboard_update()
        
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
                'score': final_score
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

def hash_token(token):
    """
    Hash the player token for secure storage
    """
    return hashlib.sha256(token.encode()).hexdigest()

def validate_player_token(player_id, player_name, token):
    """
    Basic validation of player token format
    """
    if not token or len(token) < 32:
        return False
    if not player_name or len(player_name) < 2 or len(player_name) > 20:
        return False
    return True

def broadcast_leaderboard_update():
    """
    Broadcast leaderboard update to all connected clients
    """
    try:
        # Get game configuration
        config = get_game_config()
        leaderboard_hide_time = config['leaderboard_hide_time']
        
        current_time = datetime.now().timestamp()
        leaderboard_hidden = current_time >= leaderboard_hide_time
        
        # Get top 100 players
        response = scores_table.scan()
        items = response.get('Items', [])
        
        # Filter out players with scores <= 0
        items_with_scores = [item for item in items if int(item.get('score', 0)) > 0]
        
        # Sort by score descending and take top 100
        leaderboard = sorted(items_with_scores, key=lambda x: int(x.get('score', 0)), reverse=True)[:100]
        
        # Add ranks and remove sensitive data
        for i, entry in enumerate(leaderboard):
            # Only add rank if leaderboard is not hidden
            if not leaderboard_hidden:
                entry['rank'] = i + 1
            # Remove token hash from broadcast
            if 'tokenHash' in entry:
                del entry['tokenHash']
        
        # Get all connections
        conn_response = connections_table.scan()
        if not conn_response.get('Items'):
            return
        
        apigw_management = boto3.client(
            'apigatewaymanagementapi',
            endpoint_url=os.environ['WS_ENDPOINT']
        )
        
        message = json.dumps({
            'action': 'leaderboardUpdate',
            'leaderboard': leaderboard
        }, default=decimal_default)
        
        for item in conn_response['Items']:
            connection_id = item['connectionId']
            try:
                apigw_management.post_to_connection(
                    ConnectionId=connection_id,
                    Data=message.encode('utf-8')
                )
            except apigw_management.exceptions.GoneException:
                connections_table.delete_item(Key={'connectionId': connection_id})
            except Exception as e:
                print(f"Failed to send to {connection_id}: {str(e)}")
                
    except Exception as e:
        print(f"Broadcast error: {str(e)}")

def decimal_default(obj):
    if isinstance(obj, Decimal):
        return int(obj)
    raise TypeError


def verify_active_connection(player_id):
    """
    Verify player has an active WebSocket connection and is currently holding
    Returns dict with 'valid' boolean and 'reason' string
    
    ANTI-CHEAT: Also detects multiple concurrent sessions (exploit attempt)
    """
    try:
        # Scan connections table for this player
        response = connections_table.scan(
            FilterExpression='playerId = :pid AND isHolding = :true',
            ExpressionAttributeValues={
                ':pid': player_id,
                ':true': True
            }
        )
        
        items = response.get('Items', [])
        
        if not items:
            # No active connection found where player is holding
            return {
                'valid': False,
                'reason': 'Session error. Please reload the page.'
            }
        
        # ANTI-CHEAT: Detect multiple concurrent sessions (exploit attempt)
        current_time = datetime.now().timestamp()
        active_connections = []
        
        for item in items:
            timestamp = float(item.get('timestamp', 0))
            if current_time - timestamp < CONNECTION_TIMEOUT_SECONDS:
                active_connections.append(item)
        
        if len(active_connections) == 0:
            # Connection exists but timestamp is stale
            return {
                'valid': False,
                'reason': 'Connection timeout. Please hold again.',
                'stale': True
            }
        
        if len(active_connections) > 1:
            # EXPLOIT DETECTED: Multiple concurrent sessions
            print(f"🚨 MULTIPLE SESSIONS DETECTED 🚨")
            print(f"  Player ID: {player_id}")
            print(f"  Active Sessions: {len(active_connections)}")
            print(f"  Connection IDs: {[c.get('connectionId') for c in active_connections]}")
            print(f"  Timestamp: {datetime.now().isoformat()}")
            
            return {
                'valid': False,
                'reason': 'Multiple sessions detected. Only one session allowed per player.'
            }
        
        # Single valid connection found
        return {'valid': True, 'reason': 'Valid'}
        
    except Exception as e:
        print(f"Error verifying connection: {str(e)}")
        # FAIL CLOSED: Deny request on error to prevent exploit
        return {'valid': False, 'reason': 'Connection verification failed. Please reload.'}
