# Hold Santa's Belly Project Rules

## AWS Configuration

- **Always use AWS profile**: `mannylee+sandbox-Admin`
- **Always use `--no-cli-pager` flag** in all AWS CLI commands
- **Region**: `ap-southeast-1` (Singapore)
- **Stack name**: `hohohold-my-beer-production`

## File Organization

- **All temporary files go in `temp/` folder**
  - Lambda deployment zip files: `temp/*.zip`
  - Test configuration files: `temp/*.json`
  - Any other temporary artifacts
- **Never create temp files at project root**
- The `temp/` folder is gitignored

## Deployment

- Use `./deploy.sh` to deploy the application
- The script automatically:
  - Creates `temp/` directory
  - Packages Lambda functions into `temp/*.zip`
  - Deploys CloudFormation stack
  - Updates Lambda function code
  - Syncs frontend to S3
  - Invalidates CloudFront cache

## Testing

- Use `./scripts/test-connection-timeout.sh` to test connection timeout feature
- This allows testing with shorter timeouts without affecting live users
- Always restore normal timeout (1200s) after testing

## Lambda Functions

- **Score Update**: `hold-santa-score-production`
- **Leaderboard**: `hold-santa-leaderboard-production`
- **WebSocket**: `hold-santa-websocket-production`

## Environment Variables

- `TEST_CONNECTION_TIMEOUT_SECONDS`: Override default 20-minute timeout for testing
- Default: 1200 seconds (20 minutes)
- Set via Lambda environment configuration

## Game Configuration

- **Game end time**: December 24, 2025 at 19:00 UTC+8
- **Connection timeout**: 20 minutes (configurable for testing)
- **Rate limit**: 1 point per 0.8 seconds

## Frontend URLs

- **CloudFront**: Check stack outputs for current URL
- **HTTP API**: Check stack outputs for current URL
- **WebSocket API**: Check stack outputs for current URL
