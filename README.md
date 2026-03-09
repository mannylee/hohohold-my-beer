# Hohohold My Beer - Competitive Real-time Game

A competitive real-time web game where players hold a beer to earn points. Deploy your own instance for your next team event, party, or hackathon. One command, fully serverless on AWS.

## � Game Rules

- **Enter Your Name**: Choose a unique gamer name (2-20 characters)
- **Hold to Score**: Click/tap and hold the beer 🍺
- **1 Point Per Second**: Earn points continuously while holding
- **Release to Pause**: Let go to pause scoring (game continues)
- **Compete**: Climb the real-time leaderboard
- **Change Name**: Click "Change Name" button to update your display name
- **Game Ends**: 1 week after deployment by default (configurable via DynamoDB)
- **Leaderboard Hides**: 3 hours before game end

## 🏗️ Architecture

### Frontend
- Vanilla HTML/CSS/JavaScript (no frameworks)
- Real-time WebSocket updates
- localStorage with server sync
- Touch and mouse event support
- Falling snow effect with GPU acceleration

### Backend
- **API Gateway**: HTTP + WebSocket APIs (with optional custom domains)
- **Lambda**: Python 3.11 functions (9 total)
- **DynamoDB**: Player scores, connections, and game config
- **CloudFront**: Global CDN
- **S3**: Static asset hosting

### AWS Resources
- **Region**: Your chosen AWS region
- **Stack**: `hohohold-my-beer-<environment>`
- **Profile**: Your AWS CLI profile

### Custom Domains (Optional)
- **Frontend**: `https://<your-domain>` (CloudFront)
- **HTTP API**: `https://api.<your-domain>`
- **WebSocket API**: `wss://ws.<your-domain>`

## 🔒 Security Features

- **Secure Tokens**: Crypto API generates 64-character tokens
- **Token Hashing**: SHA-256 hashing on backend
- **Anti-Impersonation**: Token validation prevents player spoofing
- **Score Protection**: Only allows +1 increment per request
- **Rate Limiting**: Max 1 request per 0.8 seconds
- **Player Binding**: Each ID permanently tied to token
- **Name Uniqueness**: Prevents duplicate player names

## 🎨 Features

- ✅ Real-time leaderboard updates (every 10 seconds)
- ✅ Live count of connected players
- ✅ Live count of currently holding players
- ✅ Countdown timer to game end
- ✅ Personal score tracking with server sync
- ✅ Mobile and desktop support
- ✅ Automatic game termination
- ✅ Username system with validation
- ✅ Change name feature (with uniqueness check)
- ✅ Secure token-based authentication
- ✅ Anti-cheat protection
- ✅ Leaderboard hiding (3 hours before end)
- ✅ Falling snow effect
- ✅ Score sync from DynamoDB (prevents localStorage drift)

## 📁 Project Structure

```
hohohold-my-beer/
├── backend/
│   └── lambda/                # Lambda functions (9 total)
│       ├── websocket_handler.py
│       ├── score_update.py
│       ├── get_leaderboard.py
│       ├── get_player_score.py
│       ├── change_name.py
│       ├── check_name.py
│       ├── check_admin.py
│       ├── get_config.py
│       └── get_leaderboard_state.py
├── frontend/                  # Static web assets
│   ├── index.html
│   ├── style.css
│   └── app.js
├── infrastructure/
│   └── cloudformation.yaml    # IaC template (entire stack)
├── scripts/
│   └── tag-all-resources.sh   # Resource tagging
├── temp/                      # Temporary build artifacts (gitignored)
├── deploy.sh                  # One-command deployment script
└── README.md
```

## 🏷️ Resource Tagging

All AWS resources are tagged with `auto-delete=no` to prevent automated cleanup.

### Quick Tag Resources
```bash
# Run automated tagging script
bash scripts/tag-all-resources.sh
```

### View Tagged Resources
```bash
# List all resources for this project
aws resourcegroupstaggingapi get-resources \
  --tag-filters Key=Project,Values=<instance-name> Key=auto-delete,Values=no \
  --profile <your-profile> \
  --region <your-region> \
  --no-cli-pager
```

### Core Tags
All resources use these tags:
- `Project`: `<instance-name>`
- `Environment`: production
- `Owner`: `<your-alias>`
- `CostCenter`: `<your-cost-center>`
- `ManagedBy`: cloudformation
- `auto-delete`: no

## 🚀 Deployment

### Prerequisites
- AWS CLI configured with a named profile
- That's it. No Docker, no Terraform, no npm install.

### One-Command Deploy

```bash
# Without custom domain — uses CloudFront URL
AWS_REGION=us-east-1 AWS_PROFILE=my-profile bash deploy.sh production my-game

# With custom domain — script handles certs, DNS, everything
AWS_REGION=us-east-1 AWS_PROFILE=my-profile bash deploy.sh production my-game game.example.com
```

The deploy script:
1. (If custom domain) Finds your Route 53 hosted zone, requests ACM certificates, creates DNS validation records, waits for issuance
2. Packages all 9 Lambda functions
3. Deploys the CloudFormation stack
4. Uploads Lambda code to each function
5. Seeds game config in DynamoDB (game end time = deploy time + 1 week at 7 PM)
6. (If no custom domain) Patches `app.js` with the API Gateway URLs
7. Syncs the frontend to S3
8. Invalidates the CloudFront cache

### Multiple Instances

Deploy as many independent instances as you want in the same AWS account — just change the instance name:

```bash
bash deploy.sh production game-one
bash deploy.sh production game-two game-two.example.com
```

Each instance gets its own DynamoDB tables, Lambda functions, API Gateways, S3 bucket, and CloudFront distribution.

### Custom Domain Details

When you pass a domain name (3rd argument), the script automatically:
- Walks up the domain hierarchy to find your existing public hosted zone
- Requests ACM certificates in `us-east-1` (CloudFront) and your stack region (API Gateway)
- Creates DNS validation records and waits for certificate issuance
- Passes all domain parameters to CloudFormation

You need a public hosted zone in Route 53 for the parent domain. The script handles everything else.

Your endpoints will be:
- Frontend: `https://<your-domain>`
- HTTP API: `https://api.<your-domain>`
- WebSocket: `wss://ws.<your-domain>`

### Tear Down

```bash
# 1. Empty the S3 bucket (CloudFormation can't delete non-empty buckets)
aws s3 rm s3://<instance-name>-frontend-<account-id>-production --recursive \
  --profile <your-profile> --region <your-region> --no-cli-pager

# 2. Delete the stack
aws cloudformation delete-stack --stack-name <instance-name>-production \
  --profile <your-profile> --region <your-region> --no-cli-pager
```

CloudFormation cleans up everything — DynamoDB, Lambda, API Gateway, CloudFront, IAM roles. ACM certificates (if custom domain was used) are not part of the stack and can be deleted manually from the ACM console if desired (they're free).

## 🛠️ Development

### Local Testing
1. Open `frontend/index.html` in a browser
2. Update API endpoints in `frontend/app.js` if needed
3. Test hold/release mechanics
4. Verify localStorage persistence

### Update Game End Time
The deploy script automatically sets the game end time to 1 week from deployment at 7 PM local time. On redeploys, it preserves the existing value.

To change it manually, update the DynamoDB config table — no redeploy needed:
```bash
# Set a custom end time (Unix epoch in seconds)
aws dynamodb put-item \
  --table-name <instance-name>-config-production \
  --item '{"configKey": {"S": "game_end_time"}, "value": {"N": "1735063200"}}' \
  --profile <your-profile> --region <your-region> --no-cli-pager
```

### Lambda Functions
- `websocket_handler.py` - WebSocket connection management and real-time broadcasts
- `score_update.py` - Score updates with anti-cheat validation
- `get_leaderboard.py` - Leaderboard retrieval
- `get_player_score.py` - Individual score sync from DynamoDB
- `change_name.py` - Player name changes
- `check_name.py` - Name uniqueness validation
- `check_admin.py` - Admin status verification
- `get_config.py` - Game configuration (end time, settings)
- `get_leaderboard_state.py` - Leaderboard visibility state

## 📊 Monitoring

### CloudWatch Logs
```bash
# View Lambda logs
aws logs tail /aws/lambda/hohohold-my-beer-score-production \
  --follow \
  --profile <your-profile> \
  --region <your-region>
```

### DynamoDB Tables
```bash
# Check scores
aws dynamodb scan \
  --table-name hohohold-my-beer-scores-production \
  --profile <your-profile> \
  --region <your-region> \
  --no-cli-pager

# Check connections
aws dynamodb scan \
  --table-name hohohold-my-beer-connections-production \
  --profile <your-profile> \
  --region <your-region> \
  --no-cli-pager
```

## 🎨 Technical Highlights

- **Progress Bar**: GPU-accelerated with `transform: scaleX()` for smooth animation
- **Snow Effect**: Optimized with `translate3d()` and `will-change` hints
- **Score Sync**: Pulls from DynamoDB every 30 seconds to prevent drift
- **Anti-Cheat**: Server-side validation allows only +1 per request
- **Responsive**: Mobile-first design with separate layouts for phone/desktop
- **Real-time**: WebSocket broadcasts for instant updates

## 📝 License

This is a sandbox project for learning and demonstration purposes.

## 🍻 Credits

Built with AWS serverless technologies for a fun competition!
