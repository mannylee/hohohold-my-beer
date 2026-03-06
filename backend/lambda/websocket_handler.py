import json
import boto3
import os
from datetime import datetime

dynamodb = boto3.resource('dynamodb')
connections_table = dynamodb.Table(os.environ['CONNECTIONS_TABLE'])
scores_table = dynamodb.Table(os.environ['SCORES_TABLE'])
config_table = dynamodb.Table(os.environ['CONFIG_TABLE'])

# Default game end time (fallback if DynamoDB read fails)
DEFAULT_GAME_END_TIME = datetime(2026, 1, 1, 2, 26, 40).timestamp()

def get_game_end_time():
    """
    Get game end time from DynamoDB
    """
    try:
        response = config_table.get_item(Key={'configKey': 'game_end_time'})
        if 'Item' in response:
            return float(response['Item'].get('value', DEFAULT_GAME_END_TIME))
        return DEFAULT_GAME_END_TIME
    except Exception as e:
        print(f"Error reading game_end_time from DynamoDB: {str(e)}")
        return DEFAULT_GAME_END_TIME

def lambda_handler(event, context):
    """
    Handle WebSocket connections, disconnections, and messages
    """
    
    route_key = event.get('requestContext', {}).get('routeKey')
    connection_id = event.get('requestContext', {}).get('connectionId')
    
    if route_key == '$connect':
        return handle_connect(connection_id, event)
    elif route_key == '$disconnect':
        return handle_disconnect(connection_id)
    elif route_key == '$default':
        return handle_message(event, connection_id)
    
    return {'statusCode': 400, 'body': 'Invalid route'}

def handle_connect(connection_id, event):
    """
    Store new WebSocket connection with IP address
    """
    try:
        # Check if game has ended
        current_time = datetime.now().timestamp()
        game_end_time = get_game_end_time()
        
        # Extract source IP address
        source_ip = event.get('requestContext', {}).get('identity', {}).get('sourceIp', 'unknown')
        
        # Log connection with IP
        print(f"🔌 NEW CONNECTION")
        print(f"  Connection ID: {connection_id}")
        print(f"  Source IP: {source_ip}")
        print(f"  Timestamp: {datetime.now().isoformat()}")
        
        connections_table.put_item(Item={
            'connectionId': connection_id,
            'isHolding': False,
            'playerId': None,
            'sourceIp': source_ip,
            'timestamp': int(current_time),
            'ttl': int(current_time) + 86400  # 24 hour TTL
        })
        
        # Send initial counts to the new connection
        apigw_management = boto3.client(
            'apigatewaymanagementapi',
            endpoint_url=os.environ['WS_ENDPOINT']
        )
        
        # Get current counts
        total_count = connections_table.scan(Select='COUNT').get('Count', 0)
        holders_response = connections_table.scan(
            FilterExpression='isHolding = :true',
            ExpressionAttributeValues={':true': True},
            Select='COUNT'
        )
        holders_count = holders_response.get('Count', 0)
        
        # Send counts to new connection
        try:
            apigw_management.post_to_connection(
                ConnectionId=connection_id,
                Data=json.dumps({
                    'action': 'activePlayers',
                    'count': total_count
                }).encode('utf-8')
            )
            apigw_management.post_to_connection(
                ConnectionId=connection_id,
                Data=json.dumps({
                    'action': 'activeHolders',
                    'count': holders_count
                }).encode('utf-8')
            )
        except:
            pass  # Connection might not be ready yet
        
        # Check if game has ended and notify
        if current_time >= game_end_time:
            try:
                apigw_management.post_to_connection(
                    ConnectionId=connection_id,
                    Data=json.dumps({'action': 'gameEnd'}).encode('utf-8')
                )
            except:
                pass
        
        # Broadcast updated player count to all OTHER connections
        broadcast_active_players_except(connection_id)
        
        return {'statusCode': 200, 'body': 'Connected'}
        
    except Exception as e:
        print(f"Connect error: {str(e)}")
        return {'statusCode': 500, 'body': str(e)}

def handle_disconnect(connection_id):
    """
    Remove WebSocket connection
    """
    try:
        connections_table.delete_item(Key={'connectionId': connection_id})
        
        # Broadcast updated counts to remaining connections
        broadcast_active_players_except()
        broadcast_active_holders()
        
        return {'statusCode': 200, 'body': 'Disconnected'}
        
    except Exception as e:
        print(f"Disconnect error: {str(e)}")
        return {'statusCode': 500, 'body': str(e)}

def handle_message(event, connection_id):
    """
    Handle incoming WebSocket messages
    """
    try:
        body = json.loads(event.get('body', '{}'))
        action = body.get('action')
        current_time = int(datetime.now().timestamp())
        
        if action == 'identify':
            # Player identifying themselves after connection
            player_id = body.get('playerId')
            
            if not player_id:
                return {'statusCode': 200, 'body': 'No player ID provided'}
            
            # Look up player name from scores table (don't trust frontend)
            player_name = None
            try:
                player_record = scores_table.get_item(Key={'playerId': player_id})
                if 'Item' in player_record:
                    player_name = player_record['Item'].get('playerName')
            except Exception as e:
                print(f"Error looking up player: {str(e)}")
            
            # Log player identification
            print(f"👤 PLAYER IDENTIFIED")
            print(f"  Connection ID: {connection_id}")
            print(f"  Player ID: {player_id}")
            print(f"  Player Name: {player_name or 'Not found in scores table'}")
            
            # Update connection with player info
            update_expr = 'SET playerId = :pid, #ts = :time, #ttl = :ttl'
            expr_values = {
                ':pid': player_id,
                ':time': current_time,
                ':ttl': current_time + 86400
            }
            
            # Only set playerName if we found it in scores table
            if player_name:
                update_expr += ', playerName = :name'
                expr_values[':name'] = player_name
            
            connections_table.update_item(
                Key={'connectionId': connection_id},
                UpdateExpression=update_expr,
                ExpressionAttributeNames={
                    '#ts': 'timestamp',
                    '#ttl': 'ttl'
                },
                ExpressionAttributeValues=expr_values
            )
            
        elif action == 'holdStart':
            player_id = body.get('playerId')
            # Update connection to mark as holding, ensure timestamp and ttl are set
            connections_table.update_item(
                Key={'connectionId': connection_id},
                UpdateExpression='SET isHolding = :true, playerId = :pid, #ts = :time, #ttl = :ttl',
                ExpressionAttributeNames={
                    '#ts': 'timestamp',
                    '#ttl': 'ttl'
                },
                ExpressionAttributeValues={
                    ':true': True,
                    ':pid': player_id,
                    ':time': current_time,
                    ':ttl': current_time + 86400
                }
            )
            broadcast_active_holders()
            
        elif action == 'holdStop':
            # Update connection to mark as not holding, refresh ttl
            connections_table.update_item(
                Key={'connectionId': connection_id},
                UpdateExpression='SET isHolding = :false, #ttl = :ttl',
                ExpressionAttributeNames={
                    '#ttl': 'ttl'
                },
                ExpressionAttributeValues={
                    ':false': False,
                    ':ttl': current_time + 86400
                }
            )
            broadcast_active_holders()
            
        elif action == 'requestCounts':
            # Send current counts to requesting connection
            send_counts_to_connection(connection_id)
        
        elif action == 'revealLeaderboard':
            # Admin command to reveal leaderboard to all players
            admin_player_id = body.get('adminPlayerId')
            
            # Verify admin status from database
            if verify_admin(admin_player_id):
                print(f"🔑 ADMIN ACTION: Reveal Leaderboard")
                print(f"  Admin Player ID: {admin_player_id}")
                print(f"  Timestamp: {datetime.now().isoformat()}")
                
                # Store state in database
                config_table.put_item(Item={
                    'configKey': 'leaderboard_visible',
                    'value': True
                })
                
                # Broadcast to all connections
                send_to_all_connections({
                    'action': 'revealLeaderboard'
                })
        
        elif action == 'hideLeaderboard':
            # Admin command to hide leaderboard from all players
            admin_player_id = body.get('adminPlayerId')
            
            # Verify admin status from database
            if verify_admin(admin_player_id):
                print(f"🔑 ADMIN ACTION: Hide Leaderboard")
                print(f"  Admin Player ID: {admin_player_id}")
                print(f"  Timestamp: {datetime.now().isoformat()}")
                
                # Store state in database
                config_table.put_item(Item={
                    'configKey': 'leaderboard_visible',
                    'value': False
                })
                
                # Broadcast to all connections
                send_to_all_connections({
                    'action': 'hideLeaderboard'
                })
        
        return {'statusCode': 200, 'body': 'Message received'}
        
    except Exception as e:
        print(f"Message error: {str(e)}")
        return {'statusCode': 500, 'body': str(e)}

def broadcast_active_holders():
    """
    Broadcast count of active holders to all clients
    """
    try:
        # Count connections where isHolding is True
        response = connections_table.scan(
            FilterExpression='isHolding = :true',
            ExpressionAttributeValues={':true': True},
            Select='COUNT'
        )
        count = response.get('Count', 0)
        
        send_to_all_connections({
            'action': 'activeHolders',
            'count': count
        })
                
    except Exception as e:
        print(f"Broadcast active holders error: {str(e)}")

def broadcast_active_players_except(exclude_connection_id=None):
    """
    Broadcast count of active players to all clients except the excluded one
    """
    try:
        response = connections_table.scan(Select='COUNT')
        count = response.get('Count', 0)
        
        send_to_all_connections({
            'action': 'activePlayers',
            'count': count
        }, exclude_connection_id)
                
    except Exception as e:
        print(f"Broadcast active players error: {str(e)}")

def send_to_all_connections(message_data, exclude_connection_id=None):
    """
    Send message to all connected clients, optionally excluding one
    """
    try:
        conn_response = connections_table.scan()
        if not conn_response.get('Items'):
            return
        
        apigw_management = boto3.client(
            'apigatewaymanagementapi',
            endpoint_url=os.environ['WS_ENDPOINT']
        )
        
        message = json.dumps(message_data)
        stale_connections = []
        
        for item in conn_response['Items']:
            connection_id = item['connectionId']
            
            # Skip excluded connection
            if exclude_connection_id and connection_id == exclude_connection_id:
                continue
            
            try:
                apigw_management.post_to_connection(
                    ConnectionId=connection_id,
                    Data=message.encode('utf-8')
                )
            except apigw_management.exceptions.GoneException:
                # Connection is stale, mark for removal
                stale_connections.append(connection_id)
            except Exception as e:
                print(f"Failed to send to {connection_id}: {str(e)}")
        
        # Clean up stale connections
        for stale_id in stale_connections:
            try:
                connections_table.delete_item(Key={'connectionId': stale_id})
                print(f"Removed stale connection: {stale_id}")
            except Exception as e:
                print(f"Failed to remove stale connection {stale_id}: {str(e)}")
                
    except Exception as e:
        print(f"Send to all error: {str(e)}")


def send_counts_to_connection(connection_id):
    """
    Send current counts to a specific connection
    """
    try:
        # Get current counts
        total_count = connections_table.scan(Select='COUNT').get('Count', 0)
        holders_response = connections_table.scan(
            FilterExpression='isHolding = :true',
            ExpressionAttributeValues={':true': True},
            Select='COUNT'
        )
        holders_count = holders_response.get('Count', 0)
        
        apigw_management = boto3.client(
            'apigatewaymanagementapi',
            endpoint_url=os.environ['WS_ENDPOINT']
        )
        
        # Send both counts
        apigw_management.post_to_connection(
            ConnectionId=connection_id,
            Data=json.dumps({
                'action': 'activePlayers',
                'count': total_count
            }).encode('utf-8')
        )
        apigw_management.post_to_connection(
            ConnectionId=connection_id,
            Data=json.dumps({
                'action': 'activeHolders',
                'count': holders_count
            }).encode('utf-8')
        )
        
        print(f"Sent counts to {connection_id}: players={total_count}, holders={holders_count}")
        
    except Exception as e:
        print(f"Error sending counts to {connection_id}: {str(e)}")


def verify_admin(player_id):
    """
    Verify if a player is an admin by checking the scores table
    """
    try:
        if not player_id:
            return False
        
        response = scores_table.get_item(Key={'playerId': player_id})
        
        if 'Item' not in response:
            return False
        
        return response['Item'].get('isAdmin', False)
        
    except Exception as e:
        print(f"Error verifying admin: {str(e)}")
        return False
