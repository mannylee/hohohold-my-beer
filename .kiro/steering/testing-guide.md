---
inclusion: manual
---

# Testing Guide

## Frontend Testing

### Manual Testing Checklist
- [ ] Username modal appears on first visit
- [ ] Username validation works (length, characters)
- [ ] Hold and release mechanics work correctly
- [ ] Score increments every second while holding
- [ ] Score persists after page refresh
- [ ] Leaderboard updates in real-time
- [ ] Countdown timer displays correctly
- [ ] Game ends at specified time
- [ ] Mobile touch events work
- [ ] Desktop mouse events work

### Browser Testing
Test in multiple browsers:
- Chrome/Edge (Chromium)
- Firefox
- Safari (if on macOS)
- Mobile browsers (iOS Safari, Chrome Mobile)

### localStorage Testing
```javascript
// Check stored data
console.log(localStorage.getItem('playerId'));
console.log(localStorage.getItem('playerName'));
console.log(localStorage.getItem('playerToken'));
console.log(localStorage.getItem('myScore'));

// Clear data to test first-time experience
localStorage.clear();
```

## Backend Testing

### Lambda Function Testing
Use AWS CLI to invoke functions:
```bash
# Test score update
aws lambda invoke \
  --function-name hold-santa-score-production \
  --payload '{"body": "{\"playerId\":\"test\",\"playerName\":\"TestUser\",\"playerToken\":\"abc123\",\"score\":10}"}' \
  --profile mannylee+sandbox-Admin \
  response.json
```

### DynamoDB Testing
```bash
# Check scores table
aws dynamodb scan \
  --table-name hold-santa-scores-production \
  --profile mannylee+sandbox-Admin \
  --no-cli-pager

# Check connections table
aws dynamodb scan \
  --table-name hold-santa-connections-production \
  --profile mannylee+sandbox-Admin \
  --no-cli-pager
```

### WebSocket Testing
Use browser console:
```javascript
const ws = new WebSocket('wss://bmaa8z3ss3.execute-api.us-east-1.amazonaws.com/production');
ws.onopen = () => console.log('Connected');
ws.onmessage = (e) => console.log('Message:', JSON.parse(e.data));
ws.onerror = (e) => console.error('Error:', e);
```

## Security Testing

### Token Validation
- Try submitting score with invalid token
- Try submitting score with another player's ID
- Try decreasing score
- Try large score jumps

### Username Validation
- Try empty username
- Try username < 2 characters
- Try username > 20 characters
- Try special characters
- Try SQL injection attempts

## Performance Testing

### Load Testing
- Multiple concurrent players
- Rapid hold/release cycles
- WebSocket connection stability
- Leaderboard update frequency

### CloudFront Cache
- Verify static assets are cached
- Check cache hit ratio
- Test invalidation propagation

## Monitoring

### CloudWatch Metrics
- Lambda invocation count
- Lambda error rate
- Lambda duration
- API Gateway 4xx/5xx errors
- DynamoDB read/write capacity

### CloudWatch Logs
```bash
# View Lambda logs
aws logs tail /aws/lambda/hold-santa-score-production \
  --follow \
  --profile mannylee+sandbox-Admin
```
