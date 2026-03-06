# Hohohold My Beer - Competitive Real-time Game

A competitive web game where players hold a beer to earn points. The player with the most points by December 24, 2025 at 7 PM UTC+8 wins!

## 🎮 Live Game
**Play Now**: https://hohoho.manny.app

## 🎯 Game Rules

- **Enter Your Name**: Choose a unique gamer name (2-20 characters)
- **Hold to Score**: Click/tap and hold the beer 🍺
- **1 Point Per Second**: Earn points continuously while holding
- **Release to Pause**: Let go to pause scoring (game continues)
- **Compete**: Climb the real-time leaderboard
- **Change Name**: Click "Change Name" button to update your display name
- **Game Ends**: December 24, 2025 at 19:00 UTC+8 (7 PM)
- **Leaderboard Hides**: 3 hours before game end (16:00 UTC+8)

## 🏗️ Architecture

### Frontend
- Vanilla HTML/CSS/JavaScript (no frameworks)
- Real-time WebSocket updates
- localStorage with server sync
- Touch and mouse event support
- Falling snow effect with GPU acceleration

### Backend
- **API Gateway**: HTTP + WebSocket APIs with custom domains
- **Lambda**: Python 3.11 functions (5 total)
- **DynamoDB**: Player scores and connections
- **CloudFront**: Global CDN
- **S3**: Static asset hosting

### AWS Resources
- **Region**: ap-southeast-1 (Singapore)
- **Stack**: hohohold-my-beer-production
- **Profile**: mannylee+sandbox-Admin

### Custom Domains
- **Frontend**: https://hohoho.manny.app (CloudFront)
- **HTTP API**: https://api.hohoho.manny.app
- **WebSocket API**: wss://ws.hohoho.manny.app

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
├── .kiro/
│   └── steering/          # Kiro AI steering files
├── backend/
│   └── lambda/           # Lambda functions
│       ├── websocket_handler.py
│       ├── score_update.py
│       ├── get_leaderboard.py
│       ├── get_player_score.py
│       └── change_name.py
├── frontend/              # Static web assets
│   ├── index.html        # Main game page
│   ├── style.css         # Styling
│   └── app.js            # Game logic
├── infrastructure/
│   └── cloudformation.yaml  # IaC template
├── scripts/
│   └── tag-all-resources.sh  # Resource tagging
├── temp/                 # Temporary files
├── deploy.sh             # Deployment script
├── README.md
├── DEPLOYMENT.md         # Deployment details
├── TAGGING_STRATEGY.md   # Tagging documentation
└── CUSTOM_DOMAIN_SETUP.md  # Domain setup guide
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
  --tag-filters Key=Project,Values=hohohold-my-beer Key=auto-delete,Values=no \
  --profile mannylee+sandbox-Admin \
  --region ap-southeast-1 \
  --no-cli-pager
```

### Core Tags
All resources use these tags:
- `Project`: hohohold-my-beer
- `Environment`: production
- `Owner`: mannylee
- `CostCenter`: sandbox
- `ManagedBy`: cloudformation
- `auto-delete`: no

See [TAGGING_STRATEGY.md](TAGGING_STRATEGY.md) for complete documentation.

## 📁 Project Structure

```
hohohold-santas-belly/
├── .kiro/
│   └── steering/          # Kiro AI steering files
├── frontend/              # Static web assets
│   ├── index.html        # Main game page
│   ├── style.css         # Styling
│   └── app.js            # Game logic
├── backend/
│   └── lambda/           # Lambda functions
│       ├── websocket_handler.py
│       ├── score_update.py
│       └── get_leaderboard.py
├── infrastructure/
│   └── cloudformation.yaml  # IaC template
├── deploy.sh             # Deployment script
├── README.md
└── DEPLOYMENT.md         # Deployment details
```

## 🚀 Deployment

### Prerequisites
- AWS CLI configured
- AWS profile: `mannylee+sandbox-Admin`
- Authenticated with `mwinit`
- Region: `ap-southeast-1`

### Quick Deploy Frontend
```bash
# Upload frontend files
aws s3 sync frontend/ s3://hohohold-my-beer-frontend-471112845673-production/ \
  --profile mannylee+sandbox-Admin \
  --region ap-southeast-1 \
  --no-cli-pager

# Invalidate CloudFront cache
aws cloudfront create-invalidation \
  --distribution-id E3KP3TH8LQMX7V \
  --paths "/*" \
  --profile mannylee+sandbox-Admin \
  --no-cli-pager
```

### Update Lambda Functions
```bash
# Package and update a function
zip -j function_name.zip backend/lambda/function_name.py
aws lambda update-function-code \
  --function-name hohohold-my-beer-FUNCTION-production \
  --zip-file fileb://function_name.zip \
  --region ap-southeast-1 \
  --profile mannylee+sandbox-Admin \
  --no-cli-pager
```

### Update CloudFormation Stack
```bash
aws cloudformation deploy \
  --template-file infrastructure/cloudformation.yaml \
  --stack-name hohohold-my-beer-production \
  --capabilities CAPABILITY_IAM \
  --region ap-southeast-1 \
  --profile mannylee+sandbox-Admin \
  --no-cli-pager
```

## 🛠️ Development

### Local Testing
1. Open `frontend/index.html` in a browser
2. Update API endpoints in `frontend/app.js` if needed
3. Test hold/release mechanics
4. Verify localStorage persistence

### Update Game End Time
Update in both frontend and backend:
- `frontend/app.js`: `CONFIG.GAME_END_TIME` and `CONFIG.LEADERBOARD_HIDE_TIME`
- `backend/lambda/score_update.py`: `GAME_END_TIME`
- `backend/lambda/websocket_handler.py`: `GAME_END_TIME`

### Lambda Functions
- `websocket_handler.py` - WebSocket connection management
- `score_update.py` - Score updates with anti-cheat
- `get_leaderboard.py` - Leaderboard retrieval
- `get_player_score.py` - Individual score sync
- `change_name.py` - Player name changes

## 📊 Monitoring

### CloudWatch Logs
```bash
# View Lambda logs
aws logs tail /aws/lambda/hohohold-my-beer-score-production \
  --follow \
  --profile mannylee+sandbox-Admin \
  --region ap-southeast-1
```

### DynamoDB Tables
```bash
# Check scores
aws dynamodb scan \
  --table-name hohohold-my-beer-scores-production \
  --profile mannylee+sandbox-Admin \
  --region ap-southeast-1 \
  --no-cli-pager

# Check connections
aws dynamodb scan \
  --table-name hohohold-my-beer-connections-production \
  --profile mannylee+sandbox-Admin \
  --region ap-southeast-1 \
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
