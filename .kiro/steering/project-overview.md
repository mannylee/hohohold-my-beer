---
inclusion: always
---

# Hold Santa's Belly - Project Overview

## Project Type
Full-stack serverless web game built on AWS

## Architecture
- **Frontend**: Vanilla HTML/CSS/JavaScript (no framework)
- **Backend**: AWS Lambda (Python 3.11)
- **Database**: DynamoDB
- **APIs**: API Gateway (HTTP + WebSocket)
- **CDN**: CloudFront
- **Storage**: S3

## Key Technologies
- WebSocket for real-time updates
- localStorage for client-side persistence
- Crypto API for secure token generation
- SHA-256 hashing for token validation

## Project Structure
```
hohohold-santas-belly/
├── frontend/           # Static web assets
│   ├── index.html     # Main game page
│   ├── style.css      # Styling
│   └── app.js         # Game logic
├── backend/
│   └── lambda/        # Lambda function code
│       ├── websocket_handler.py
│       ├── score_update.py
│       └── get_leaderboard.py
├── infrastructure/
│   └── cloudformation.yaml  # IaC template
├── deploy.sh          # Deployment script
├── README.md
└── DEPLOYMENT.md      # Deployment details
```

## AWS Resources
- Stack Name: `hold-santa-production`
- Region: `us-east-1`
- Profile: `mannylee+sandbox-Admin`
- CloudFront URL: https://d2id857u0vv22b.cloudfront.net

## Game Mechanics
- Players hold Santa's belly to earn points (1 point/second)
- Releasing pauses scoring but doesn't end the game
- Real-time leaderboard via WebSocket
- Game ends: December 24, 2025 at 18:00 UTC+8

## Security Features
- Secure token-based player authentication
- SHA-256 token hashing on backend
- Score manipulation prevention
- Anti-impersonation measures
