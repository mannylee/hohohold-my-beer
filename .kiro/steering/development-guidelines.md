---
inclusion: always
---

# Development Guidelines

## Code Style

### Frontend (JavaScript)
- Use ES6+ features (classes, arrow functions, async/await)
- No external dependencies - keep it vanilla
- Use meaningful variable names
- Add comments for complex logic

### Backend (Python)
- Follow PEP 8 style guide
- Use type hints where appropriate
- Handle errors gracefully with try/except
- Log errors for debugging

## Security Best Practices

### Token Management
- Never expose tokens in logs or error messages
- Always hash tokens before storing in DynamoDB
- Validate token format and length
- Use SHA-256 for hashing

### Score Validation
- Prevent score decreases
- Limit score increments to reasonable values
- Validate all input from clients
- Check game end time before processing updates

### Player Identity
- Validate username format (2-20 chars, alphanumeric + _ -)
- Tie player ID permanently to token
- Detect and reject impersonation attempts

## AWS CLI Commands
Always include `--no-cli-pager` flag to prevent interactive pagers:
```bash
aws lambda update-function-code \
  --function-name hold-santa-score-production \
  --zip-file fileb://score_update.zip \
  --region us-east-1 \
  --profile mannylee+sandbox-Admin \
  --no-cli-pager
```

## Deployment Process

1. **Update Code**: Make changes to frontend or backend
2. **Test Locally**: Open frontend/index.html in browser
3. **Package Lambda**: `zip -j function.zip backend/lambda/function.py`
4. **Update Lambda**: Use AWS CLI to update function code
5. **Upload Frontend**: `aws s3 sync frontend/ s3://bucket/`
6. **Invalidate Cache**: `aws cloudfront create-invalidation --distribution-id ID --paths "/*"`

## Common Tasks

### Update Game End Time
- Frontend: `CONFIG.GAME_END_TIME` in app.js
- Backend: `GAME_END_TIME` in score_update.py and websocket_handler.py

### Add New API Endpoint
1. Create Lambda function in backend/lambda/
2. Add function to CloudFormation template
3. Add API Gateway route
4. Add Lambda permission
5. Deploy stack
6. Update frontend CONFIG

### Debug Issues
- Check CloudWatch Logs for Lambda errors
- Use browser DevTools console for frontend errors
- Verify WebSocket connection status
- Check DynamoDB for data consistency
