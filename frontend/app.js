// Configuration - Loaded from backend
// API URLs are derived from the current page domain:
//   page at example.com -> api.example.com / ws.example.com
//   page at localhost   -> falls back to raw API Gateway URLs (set below)
const CURRENT_HOST = window.location.hostname;
const IS_CUSTOM_DOMAIN = CURRENT_HOST !== 'localhost' && !CURRENT_HOST.endsWith('.cloudfront.net');
const CONFIG = {
    HTTP_API: IS_CUSTOM_DOMAIN ? `https://api.${CURRENT_HOST}` : '',  // Set fallback after deploy
    WS_API: IS_CUSTOM_DOMAIN ? `wss://ws.${CURRENT_HOST}` : '',      // Set fallback after deploy
    GAME_END_TIME: null,  // Loaded from /config API
    LEADERBOARD_HIDE_TIME: null  // Loaded from /config API
};

class HoldSantaGame {
    constructor() {
        this.ws = null;
        this.reconnectAttempts = 0;
        this.maxReconnectAttempts = 5;
        
        // Game state
        this.myScore = 0;
        this.myRank = null;
        this.activeHolders = 0;
        this.activePlayers = 0;
        this.isHolding = false;
        this.holdStartTime = null;
        this.holdInterval = null;
        this.playerId = null;
        this.playerName = null;
        this.playerToken = null;
        this.gameEnded = false;
        this.leaderboardHidden = false;
        this.isAdmin = false;
        this.configLoaded = false;
        
        // Leaderboard
        this.leaderboard = [];
        
        this.init();
    }

    async init() {
        // Load configuration from backend first
        await this.loadConfig();
        
        // Check if player has identity
        if (!this.checkPlayerIdentity()) {
            this.showUsernamePrompt();
        } else {
            this.startGame();
        }
    }

    async loadConfig() {
        try {
            const response = await fetch(`${CONFIG.HTTP_API}/config`);
            const data = await response.json();
            
            CONFIG.GAME_END_TIME = data.game_end_time;
            CONFIG.LEADERBOARD_HIDE_TIME = data.leaderboard_hide_time;
            
            // Check if leaderboard should be hidden
            if (!data.leaderboard_visible) {
                this.leaderboardHidden = true;
                // Hide the leaderboard DOM element immediately
                setTimeout(() => {
                    const leaderboard = document.querySelector('.leaderboard');
                    if (leaderboard) {
                        leaderboard.style.display = 'none';
                    }
                }, 100);
            }
            
            // Check if game has already ended
            if (Date.now() >= CONFIG.GAME_END_TIME) {
                this.gameEnded = true;
            }
            
            this.configLoaded = true;
            console.log('Config loaded from backend');
        } catch (error) {
            console.error('Failed to load config:', error);
            // Use fallback values
            CONFIG.GAME_END_TIME = new Date('2025-12-24T19:00:00+08:00').getTime();
            CONFIG.LEADERBOARD_HIDE_TIME = new Date('2025-12-24T16:00:00+08:00').getTime();
            this.configLoaded = true;
        }
    }

    checkPlayerIdentity() {
        const playerId = localStorage.getItem('playerId');
        const playerName = localStorage.getItem('playerName');
        const playerToken = localStorage.getItem('playerToken');
        
        if (playerId && playerName && playerToken) {
            this.playerId = playerId;
            this.playerName = playerName;
            this.playerToken = playerToken;
            return true;
        }
        return false;
    }

    showUsernamePrompt() {
        const modal = document.getElementById('usernameModal');
        modal.classList.add('show');
        
        const input = document.getElementById('usernameInput');
        const button = document.getElementById('usernameSubmit');
        const error = document.getElementById('usernameError');
        
        button.addEventListener('click', async () => {
            const username = input.value.trim();
            
            if (!username) {
                error.textContent = 'Please enter a name';
                error.style.display = 'block';
                return;
            }
            
            if (username.length < 2 || username.length > 20) {
                error.textContent = 'Name must be 2-20 characters';
                error.style.display = 'block';
                return;
            }
            
            if (!/^[a-zA-Z0-9_-]+$/.test(username)) {
                error.textContent = 'Only letters, numbers, _ and - allowed';
                error.style.display = 'block';
                return;
            }
            
            // Check if name is available
            button.disabled = true;
            button.textContent = 'Checking...';
            
            try {
                const response = await fetch(`${CONFIG.HTTP_API}/check-name`, {
                    method: 'POST',
                    headers: { 'Content-Type': 'application/json' },
                    body: JSON.stringify({ playerName: username })
                });
                
                const data = await response.json();
                
                if (!data.available) {
                    error.textContent = data.error || 'Name not available';
                    error.style.display = 'block';
                    button.disabled = false;
                    button.textContent = 'Start Playing';
                    return;
                }
                
                // Name is available, proceed
                this.createPlayerIdentity(username);
                modal.classList.remove('show');
                this.startGame();
                
            } catch (err) {
                error.textContent = 'Network error. Please try again.';
                error.style.display = 'block';
                button.disabled = false;
                button.textContent = 'Start Playing';
            }
        });
        
        input.addEventListener('keypress', (e) => {
            if (e.key === 'Enter') {
                button.click();
            }
        });
    }

    createPlayerIdentity(username) {
        // Generate unique player ID and secure token
        this.playerId = 'player_' + Date.now() + '_' + Math.random().toString(36).substring(2, 11);
        this.playerName = username;
        this.playerToken = this.generateSecureToken();
        
        // Save to localStorage
        localStorage.setItem('playerId', this.playerId);
        localStorage.setItem('playerName', this.playerName);
        localStorage.setItem('playerToken', this.playerToken);
    }

    generateSecureToken() {
        // Generate a secure random token
        const array = new Uint8Array(32);
        crypto.getRandomValues(array);
        return Array.from(array, byte => byte.toString(16).padStart(2, '0')).join('');
    }

    startGame() {
        // Check admin status from backend
        this.checkAdminStatus();
        
        this.loadPersonalStats();
        this.setupEventListeners();
        this.setupChangeNameButton();
        this.setupGameOverModalClose();
        this.connectWebSocket();
        this.fetchLeaderboard();
        this.startCountdown();
        this.checkGameStatus();
        this.startPeriodicLeaderboardRefresh();
        this.startPeriodicCountRefresh();
        this.syncScoreFromServer(); // Initial sync on load
        this.startPeriodicScoreSync(); // Periodic sync
    }

    async checkAdminStatus() {
        console.log('Checking admin status for player:', this.playerId);
        try {
            const response = await fetch(`${CONFIG.HTTP_API}/check-admin`, {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({
                    playerId: this.playerId,
                    playerToken: this.playerToken
                })
            });
            
            const data = await response.json();
            console.log('Admin check response:', data);
            this.isAdmin = data.isAdmin || false;
            
            if (this.isAdmin) {
                console.log('🔑 Admin mode activated');
                this.setupAdminControls();
            } else {
                console.log('Regular player mode');
            }
        } catch (error) {
            console.error('Failed to check admin status:', error);
            this.isAdmin = false;
        }
    }

    async syncScoreFromServer() {
        try {
            const response = await fetch(`${CONFIG.HTTP_API}/player-score?playerId=${this.playerId}`);
            const data = await response.json();
            
            if (data.score !== undefined) {
                const serverScore = data.score;
                
                // Always use server as source of truth
                if (serverScore !== this.myScore) {
                    console.log(`Score sync: Local=${this.myScore}, Server=${serverScore}, syncing to server value`);
                    this.myScore = serverScore;
                    this.updateMyScore(this.myScore);
                    this.savePersonalStats();
                    
                    // Show notification if score was corrected downward
                    if (serverScore < this.myScore) {
                        console.warn('Score corrected: localStorage was higher than server');
                    }
                }
            }
        } catch (error) {
            console.error('Failed to sync score from server:', error);
        }
    }

    startPeriodicScoreSync() {
        // Sync score from server every 30 seconds
        this.scoreSyncInterval = setInterval(() => {
            if (!this.gameEnded) {
                // Sync even when holding to catch any drift
                this.syncScoreFromServer();
            }
        }, 30000); // 30 seconds
    }

    startPeriodicCountRefresh() {
        // Refresh counts every 3 seconds for the first 15 seconds to ensure proper loading
        let refreshCount = 0;
        const refreshInterval = setInterval(() => {
            refreshCount++;
            if (this.ws && this.ws.readyState === WebSocket.OPEN) {
                this.ws.send(JSON.stringify({
                    action: 'requestCounts'
                }));
            }
            
            // Stop after 5 refreshes (15 seconds)
            if (refreshCount >= 5) {
                clearInterval(refreshInterval);
            }
        }, 3000);
    }

    startPeriodicLeaderboardRefresh() {
        // Fetch leaderboard every 10 seconds for observers
        this.leaderboardRefreshInterval = setInterval(() => {
            if (!this.leaderboardHidden && !this.gameEnded) {
                this.fetchLeaderboard();
            }
        }, 10000); // 10 seconds
    }

    loadPersonalStats() {
        const saved = localStorage.getItem('myScore');
        this.myScore = saved ? parseInt(saved, 10) : 0;
        this.updateMyScore(this.myScore);
    }

    savePersonalStats() {
        localStorage.setItem('myScore', this.myScore.toString());
    }

    setupEventListeners() {
        const santaButton = document.getElementById('santaButton');
        
        // Mouse events
        santaButton.addEventListener('mousedown', (e) => {
            e.preventDefault();
            this.startHolding();
        });
        
        document.addEventListener('mouseup', () => {
            this.stopHolding();
        });
        
        // Touch events for mobile
        santaButton.addEventListener('touchstart', (e) => {
            e.preventDefault();
            this.startHolding();
        });
        
        document.addEventListener('touchend', () => {
            this.stopHolding();
        });
        
        document.addEventListener('touchcancel', () => {
            this.stopHolding();
        });
    }

    checkGameStatus() {
        const now = Date.now();
        if (now >= CONFIG.GAME_END_TIME) {
            this.endGame();
        }
    }

    startCountdown() {
        const updateCountdown = () => {
            // Wait for config to load
            if (!CONFIG.GAME_END_TIME) {
                const timerElement = document.getElementById('countdownTimer');
                timerElement.textContent = 'Loading...';
                return;
            }
            
            const now = Date.now();
            const timeLeft = CONFIG.GAME_END_TIME - now;
            
            if (timeLeft <= 0) {
                // Game has ended - show formatted end date
                const endDate = new Date(CONFIG.GAME_END_TIME);
                const options = { day: 'numeric', month: 'long', year: 'numeric', hour: '2-digit', minute: '2-digit', hour12: false };
                const formattedDate = endDate.toLocaleDateString('en-GB', options).replace(',', '');
                
                const countdownLabel = document.querySelector('.countdown-label');
                const timerElement = document.getElementById('countdownTimer');
                
                countdownLabel.textContent = 'Game Ended On:';
                timerElement.textContent = formattedDate;
                timerElement.classList.add('urgent');
                
                this.endGame();
                return;
            }
            
            // Check if leaderboard should be hidden
            if (now >= CONFIG.LEADERBOARD_HIDE_TIME && !this.leaderboardHidden && !this.isAdmin) {
                this.hideLeaderboard();
            }
            
            const days = Math.floor(timeLeft / (1000 * 60 * 60 * 24));
            const hours = Math.floor((timeLeft % (1000 * 60 * 60 * 24)) / (1000 * 60 * 60));
            const minutes = Math.floor((timeLeft % (1000 * 60 * 60)) / (1000 * 60));
            const seconds = Math.floor((timeLeft % (1000 * 60)) / 1000);
            
            const timerElement = document.getElementById('countdownTimer');
            timerElement.textContent = `${days}d ${hours}h ${minutes}m ${seconds}s`;
            
            // Add urgent class if less than 1 hour
            if (timeLeft < 3600000) {
                timerElement.classList.add('urgent');
            }
        };
        
        updateCountdown();
        setInterval(updateCountdown, 1000);
    }

    hideLeaderboard() {
        this.leaderboardHidden = true;
        const leaderboard = document.querySelector('.leaderboard');
        if (leaderboard) {
            leaderboard.style.display = 'none';
        }
        
        // Show message
        const instructions = document.getElementById('instructions');
        instructions.innerHTML = '<p>🎯 Hold the beer to earn points!</p><p>🏆 Leaderboard hidden - Final results revealed at game end!</p>';
    }

    startHolding() {
        if (this.gameEnded || this.isHolding) return;
        
        this.isHolding = true;
        this.holdStartTime = Date.now();
        
        const santaButton = document.getElementById('santaButton');
        const holdIndicator = document.getElementById('holdIndicator');
        const holdProgress = document.getElementById('holdProgress');
        
        santaButton.classList.add('holding');
        holdIndicator.classList.add('active');
        
        // Cache the start time for performance
        const startTime = this.holdStartTime;
        
        // Visual feedback loop - optimized with cached references
        const updateProgress = () => {
            if (!this.isHolding) return;
            
            const elapsed = Date.now() - startTime;
            const progress = (elapsed % 1000) / 10; // 0-100 over 1 second
            
            // Use transform instead of width for better performance
            holdProgress.style.transform = `scaleX(${progress / 100})`;
            
            this.progressAnimationFrame = requestAnimationFrame(updateProgress);
        };
        this.progressAnimationFrame = requestAnimationFrame(updateProgress);
        
        // Score increment loop (every second)
        this.holdInterval = setInterval(() => {
            if (!this.isHolding) return;
            
            this.myScore++;
            this.updateMyScore(this.myScore);
            this.savePersonalStats();
            this.sendScoreUpdate();
            this.createSparkle();
        }, 1000);
        
        // Notify server
        this.sendHoldStart();
    }

    stopHolding() {
        if (!this.isHolding) return;
        
        this.isHolding = false;
        
        // Cancel animation frame
        if (this.progressAnimationFrame) {
            cancelAnimationFrame(this.progressAnimationFrame);
            this.progressAnimationFrame = null;
        }
        
        const santaButton = document.getElementById('santaButton');
        const holdIndicator = document.getElementById('holdIndicator');
        
        santaButton.classList.remove('holding');
        holdIndicator.classList.remove('active');
        
        if (this.holdInterval) {
            clearInterval(this.holdInterval);
            this.holdInterval = null;
        }
        
        // Notify server
        this.sendHoldStop();
    }

    createSparkle() {
        const container = document.getElementById('holdEffect');
        const emojis = ['✨', '⭐', '💫', '🌟', '⚡'];
        
        const sparkle = document.createElement('div');
        sparkle.className = 'sparkle';
        sparkle.textContent = emojis[Math.floor(Math.random() * emojis.length)];
        
        const angle = Math.random() * Math.PI * 2;
        const distance = 80 + Math.random() * 40;
        sparkle.style.setProperty('--tx', `${Math.cos(angle) * distance}px`);
        sparkle.style.setProperty('--ty', `${Math.sin(angle) * distance}px`);
        
        container.appendChild(sparkle);
        setTimeout(() => sparkle.remove(), 1500);
    }

    async sendScoreUpdate() {
        try {
            const response = await fetch(`${CONFIG.HTTP_API}/score`, {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({
                    playerId: this.playerId,
                    playerName: this.playerName,
                    playerToken: this.playerToken,
                    score: this.myScore
                })
            });
            
            const data = await response.json();
            
            // Check if name is already taken (new player with duplicate name)
            if (!data.success && data.nameTaken) {
                console.error('Name already taken - prompting for new name');
                this.stopHolding();
                this.handleNameTaken();
                return;
            }
            
            // Check if connection is stale (timed out)
            if (!data.success && data.stale) {
                console.warn('Connection timeout detected - stopping hold');
                this.stopHolding();
                // Don't show error to user, just silently stop
            }
        } catch (error) {
            console.error('Failed to update score:', error);
        }
    }

    handleNameTaken() {
        // Clear localStorage to force new name selection
        localStorage.removeItem('playerId');
        localStorage.removeItem('playerName');
        localStorage.removeItem('playerToken');
        
        // Show error and reload
        alert('The name you chose is already taken by another player. Please choose a different name.');
        window.location.reload();
    }

    async sendHoldStart() {
        if (this.ws && this.ws.readyState === WebSocket.OPEN) {
            this.ws.send(JSON.stringify({
                action: 'holdStart',
                playerId: this.playerId
            }));
        }
    }

    async sendHoldStop() {
        if (this.ws && this.ws.readyState === WebSocket.OPEN) {
            this.ws.send(JSON.stringify({
                action: 'holdStop',
                playerId: this.playerId
            }));
        }
    }

    async fetchLeaderboard() {
        try {
            const response = await fetch(`${CONFIG.HTTP_API}/leaderboard`);
            const data = await response.json();
            this.leaderboard = data.leaderboard || [];
            this.updateLeaderboard();
            this.updateMyRank();
        } catch (error) {
            console.error('Failed to fetch leaderboard:', error);
        }
    }

    connectWebSocket() {
        this.updateConnectionStatus(false, 'Connecting...');
        
        this.ws = new WebSocket(CONFIG.WS_API);
        
        this.ws.onopen = () => {
            console.log('WebSocket connected');
            this.reconnectAttempts = 0;
            this.updateConnectionStatus(true, 'Connected');
            
            // Send player identity immediately after connection (if available)
            if (this.ws && this.ws.readyState === WebSocket.OPEN && this.playerId && this.playerName) {
                this.ws.send(JSON.stringify({
                    action: 'identify',
                    playerId: this.playerId
                }));
            }
            
            // Request initial counts after connection is established
            setTimeout(() => {
                if (this.ws && this.ws.readyState === WebSocket.OPEN) {
                    this.ws.send(JSON.stringify({
                        action: 'requestCounts'
                    }));
                }
            }, 500); // Small delay to ensure backend is ready
        };
        
        this.ws.onmessage = (event) => {
            const data = JSON.parse(event.data);
            this.handleWebSocketMessage(data);
        };
        
        this.ws.onerror = (error) => {
            console.error('WebSocket error:', error);
        };
        
        this.ws.onclose = () => {
            console.log('WebSocket disconnected');
            this.updateConnectionStatus(false, 'Disconnected');
            if (!this.gameEnded) {
                this.attemptReconnect();
            }
        };
    }

    handleWebSocketMessage(data) {
        console.log('WebSocket message received:', data.action);
        switch(data.action) {
            case 'leaderboardUpdate':
                if (!this.leaderboardHidden) {
                    this.leaderboard = data.leaderboard || [];
                    this.updateLeaderboard();
                    this.updateMyRank();
                }
                break;
            case 'activeHolders':
                this.activeHolders = data.count || 0;
                this.updateActiveHolders();
                break;
            case 'activePlayers':
                this.activePlayers = data.count || 0;
                this.updateActivePlayers();
                break;
            case 'gameEnd':
                this.endGame();
                break;
            case 'revealLeaderboard':
                console.log('Received revealLeaderboard message, isAdmin:', this.isAdmin);
                if (!this.isAdmin) {
                    this.revealLeaderboard();
                }
                break;
            case 'hideLeaderboard':
                console.log('Received hideLeaderboard message, isAdmin:', this.isAdmin);
                if (!this.isAdmin) {
                    this.hideLeaderboardForPlayers();
                }
                break;
        }
    }

    updateMyScore(score) {
        const element = document.getElementById('myScore');
        element.textContent = score.toLocaleString();
        
        element.style.transform = 'scale(1.15)';
        setTimeout(() => element.style.transform = 'scale(1)', 150);
    }

    updateMyRank() {
        const myEntry = this.leaderboard.find(entry => entry.playerId === this.playerId);
        if (myEntry) {
            this.myRank = myEntry.rank;
            // Show "?" if rank is null/undefined (leaderboard hidden), otherwise show rank number
            const rankDisplay = (this.myRank === null || this.myRank === undefined) ? '?' : `#${this.myRank}`;
            document.getElementById('myRank').textContent = `Rank: ${rankDisplay}`;
        } else {
            document.getElementById('myRank').textContent = 'Rank: -';
        }
    }

    updateActiveHolders() {
        document.getElementById('activeHolders').textContent = this.activeHolders;
    }

    updateActivePlayers() {
        document.getElementById('activePlayers').textContent = this.activePlayers;
    }

    updateLeaderboard() {
        if (this.leaderboardHidden) {
            return; // Don't update if hidden
        }
        
        const container = document.getElementById('leaderboardList');
        
        if (this.leaderboard.length === 0) {
            container.innerHTML = '<div class="loading">No players yet. Be the first!</div>';
            return;
        }
        
        container.innerHTML = '';
        
        // Show all players (not just top 10)
        this.leaderboard.forEach((entry, index) => {
            const div = document.createElement('div');
            div.className = 'leaderboard-entry';
            
            if (entry.playerId === this.playerId) {
                div.classList.add('me');
            }
            
            if (index < 3) {
                div.classList.add('top3');
            }
            
            const medals = ['🥇', '🥈', '🥉'];
            const rankDisplay = index < 3 ? medals[index] : `#${index + 1}`;
            
            div.innerHTML = `
                <div class="entry-rank">${rankDisplay}</div>
                <div class="entry-player">${entry.playerId === this.playerId ? `You (${this.playerName})` : (entry.playerName || 'Player')}</div>
                <div class="entry-score">${entry.score.toLocaleString()}</div>
            `;
            
            container.appendChild(div);
        });
    }

    updateConnectionStatus(connected, text) {
        const dot = document.getElementById('connectionStatus');
        const statusText = document.getElementById('connectionText');
        
        if (connected) {
            dot.classList.add('connected');
        } else {
            dot.classList.remove('connected');
        }
        
        statusText.textContent = text;
    }

    attemptReconnect() {
        if (this.reconnectAttempts < this.maxReconnectAttempts) {
            this.reconnectAttempts++;
            const delay = Math.min(1000 * Math.pow(2, this.reconnectAttempts), 30000);
            
            this.updateConnectionStatus(false, `Reconnecting in ${delay/1000}s...`);
            
            setTimeout(() => {
                console.log(`Reconnect attempt ${this.reconnectAttempts}`);
                this.connectWebSocket();
            }, delay);
        } else {
            this.updateConnectionStatus(false, 'Connection failed. Refresh page.');
        }
    }

    endGame() {
        if (this.gameEnded) return;
        
        this.gameEnded = true;
        this.stopHolding();
        
        // Stop all periodic intervals
        if (this.leaderboardRefreshInterval) {
            clearInterval(this.leaderboardRefreshInterval);
        }
        if (this.scoreSyncInterval) {
            clearInterval(this.scoreSyncInterval);
        }
        
        // Fetch final leaderboard and score
        this.fetchLeaderboard();
        this.syncScoreFromServer();
        
        // Disable button
        const santaButton = document.getElementById('santaButton');
        santaButton.style.opacity = '0.5';
        santaButton.style.cursor = 'not-allowed';
        
        // Admin controls leaderboard visibility after game ends
        if (!this.isAdmin) {
            // Regular players: keep leaderboard hidden
            if (this.leaderboardHidden) {
                // Stay hidden - admin will reveal when ready
                document.getElementById('instructions').innerHTML = '<p>🍺 Game has ended! Final results coming soon! 🍺</p>';
            } else {
                // Show game over modal
                const modal = document.getElementById('gameOverModal');
                document.getElementById('finalScore').textContent = this.myScore.toLocaleString();
                const rankDisplay = (this.myRank === null || this.myRank === undefined) ? '?' : `#${this.myRank}`;
                document.getElementById('finalRank').textContent = rankDisplay;
                modal.classList.add('show');
                document.getElementById('instructions').innerHTML = '<p>🍺 Game has ended! Thanks for playing! 🍺</p>';
            }
        } else {
            // Admin: show leaderboard and controls
            if (this.leaderboardHidden) {
                this.showAdminLeaderboardControls();
            }
            document.getElementById('instructions').innerHTML = '<p>🔑 Admin: Control leaderboard visibility below</p>';
        }
    }

    setupChangeNameButton() {
        const button = document.getElementById('changeNameButton');
        button.addEventListener('click', () => {
            this.showChangeNameModal();
        });
    }

    setupGameOverModalClose() {
        const closeButton = document.getElementById('closeGameOverModal');
        if (closeButton) {
            closeButton.addEventListener('click', () => {
                const modal = document.getElementById('gameOverModal');
                modal.classList.remove('show');
            });
        }
    }

    showChangeNameModal() {
        const modal = document.getElementById('usernameModal');
        const title = document.getElementById('usernameModalTitle');
        const text = document.getElementById('usernameModalText');
        const input = document.getElementById('usernameInput');
        const submitButton = document.getElementById('usernameSubmit');
        const error = document.getElementById('usernameError');
        
        // Update modal for name change
        title.textContent = '🍺 Change Your Name 🍺';
        text.textContent = 'Enter your new gamer name:';
        input.value = this.playerName;
        submitButton.textContent = 'Change Name';
        error.style.display = 'none';
        
        modal.classList.add('show');
        
        // Remove old event listeners by cloning
        const newSubmitButton = submitButton.cloneNode(true);
        submitButton.parentNode.replaceChild(newSubmitButton, submitButton);
        
        newSubmitButton.addEventListener('click', async () => {
            const newName = input.value.trim();
            
            if (!newName) {
                error.textContent = 'Please enter a name';
                error.style.display = 'block';
                return;
            }
            
            if (newName.length < 2 || newName.length > 20) {
                error.textContent = 'Name must be 2-20 characters';
                error.style.display = 'block';
                return;
            }
            
            if (!/^[a-zA-Z0-9_-]+$/.test(newName)) {
                error.textContent = 'Only letters, numbers, _ and - allowed';
                error.style.display = 'block';
                return;
            }
            
            if (newName === this.playerName) {
                error.textContent = 'That\'s already your name!';
                error.style.display = 'block';
                return;
            }
            
            // Call API to change name
            try {
                const response = await fetch(`${CONFIG.HTTP_API}/change-name`, {
                    method: 'POST',
                    headers: { 'Content-Type': 'application/json' },
                    body: JSON.stringify({
                        playerId: this.playerId,
                        playerToken: this.playerToken,
                        newName: newName
                    })
                });
                
                const data = await response.json();
                
                if (data.success) {
                    this.playerName = newName;
                    localStorage.setItem('playerName', newName);
                    modal.classList.remove('show');
                    alert(`Name changed to "${newName}"!`);
                    this.fetchLeaderboard(); // Refresh to show new name
                } else {
                    error.textContent = data.error || 'Failed to change name';
                    error.style.display = 'block';
                }
            } catch (err) {
                error.textContent = 'Network error. Please try again.';
                error.style.display = 'block';
            }
        });
    }

    setupAdminControls() {
        console.log('Setting up admin controls - adding badge');
        // Add admin indicator
        const header = document.querySelector('.header');
        const adminBadge = document.createElement('div');
        adminBadge.style.cssText = 'position: absolute; top: 10px; right: 10px; background: #ff6b6b; color: white; padding: 5px 10px; border-radius: 5px; font-size: 12px; font-weight: bold; cursor: pointer;';
        adminBadge.textContent = '🔑 ADMIN';
        adminBadge.title = 'Click to show admin controls';
        adminBadge.addEventListener('click', () => {
            console.log('Admin badge clicked - showing controls');
            this.showAdminLeaderboardControls();
        });
        header.appendChild(adminBadge);
        console.log('Admin badge added');
    }

    showAdminLeaderboardControls() {
        console.log('Creating admin control panel');
        
        // Remove existing panel if it exists
        const existing = document.getElementById('adminControls');
        if (existing) {
            existing.remove();
        }
        
        // Create admin control panel
        const controlPanel = document.createElement('div');
        controlPanel.id = 'adminControls';
        controlPanel.style.cssText = 'position: fixed; bottom: 20px; right: 20px; background: rgba(0,0,0,0.9); padding: 20px; border-radius: 10px; z-index: 10000; border: 2px solid #ffd700;';
        
        controlPanel.innerHTML = `
            <div style="color: #ffd700; font-weight: bold; margin-bottom: 10px;">🔑 Admin Controls</div>
            <button id="revealLeaderboardBtn" style="width: 100%; padding: 10px; margin-bottom: 10px; background: #4CAF50; color: white; border: none; border-radius: 5px; cursor: pointer; font-weight: bold;">
                📊 Reveal Leaderboard to All
            </button>
            <button id="hideLeaderboardBtn" style="width: 100%; padding: 10px; background: #f44336; color: white; border: none; border-radius: 5px; cursor: pointer; font-weight: bold;">
                🔒 Hide Leaderboard from All
            </button>
            <button id="closeAdminControlsBtn" style="width: 100%; padding: 10px; margin-top: 10px; background: #666; color: white; border: none; border-radius: 5px; cursor: pointer; font-weight: bold;">
                ✕ Close
            </button>
        `;
        
        document.body.appendChild(controlPanel);
        console.log('Admin control panel added to DOM');
        
        // Add event listeners
        document.getElementById('revealLeaderboardBtn').addEventListener('click', () => {
            console.log('Reveal button clicked');
            this.broadcastLeaderboardReveal();
        });
        
        document.getElementById('hideLeaderboardBtn').addEventListener('click', () => {
            console.log('Hide button clicked');
            this.broadcastLeaderboardHide();
        });
        
        document.getElementById('closeAdminControlsBtn').addEventListener('click', () => {
            controlPanel.remove();
        });
        
        console.log('Event listeners attached to admin buttons');
        
        // Admin can always see leaderboard
        const leaderboard = document.querySelector('.leaderboard');
        if (leaderboard) {
            leaderboard.style.display = 'block';
        }
        this.leaderboardHidden = false;
        this.updateLeaderboard();
    }

    broadcastLeaderboardReveal() {
        console.log('Admin: Revealing leaderboard to all players');
        // Send message to all clients to show leaderboard
        if (this.ws && this.ws.readyState === WebSocket.OPEN) {
            this.ws.send(JSON.stringify({
                action: 'revealLeaderboard',
                adminPlayerId: this.playerId
            }));
            
            // Also reveal for admin locally
            const leaderboard = document.querySelector('.leaderboard');
            if (leaderboard) {
                leaderboard.style.display = 'block';
            }
            this.leaderboardHidden = false;
            this.updateLeaderboard();
            
            alert('Leaderboard revealed to all players!');
        } else {
            alert('WebSocket not connected. Please try again.');
        }
    }

    broadcastLeaderboardHide() {
        console.log('Admin: Hiding leaderboard from all players');
        // Send message to all clients to hide leaderboard
        if (this.ws && this.ws.readyState === WebSocket.OPEN) {
            this.ws.send(JSON.stringify({
                action: 'hideLeaderboard',
                adminPlayerId: this.playerId
            }));
            
            // Don't hide for admin - they should always see it
            // Just update the flag so we know it's hidden for others
            this.leaderboardHidden = true;
            
            alert('Leaderboard hidden from all players! (You can still see it)');
        } else {
            alert('WebSocket not connected. Please try again.');
        }
    }

    revealLeaderboard() {
        const leaderboard = document.querySelector('.leaderboard');
        if (leaderboard) {
            leaderboard.style.display = 'block';
        }
        this.leaderboardHidden = false;
        this.updateLeaderboard();
        
        // Show game over modal if game ended
        if (this.gameEnded) {
            const modal = document.getElementById('gameOverModal');
            document.getElementById('finalScore').textContent = this.myScore.toLocaleString();
            document.getElementById('finalRank').textContent = this.myRank ? `#${this.myRank}` : '-';
            modal.classList.add('show');
        }
        
        document.getElementById('instructions').innerHTML = '<p>🍺 Game has ended! Thanks for playing! 🍺</p>';
    }

    hideLeaderboardForPlayers() {
        const leaderboard = document.querySelector('.leaderboard');
        if (leaderboard) {
            leaderboard.style.display = 'none';
        }
        this.leaderboardHidden = true;
        
        // Hide game over modal
        const modal = document.getElementById('gameOverModal');
        modal.classList.remove('show');
        
        document.getElementById('instructions').innerHTML = '<p>🍺 Game has ended! Final results coming soon! 🍺</p>';
    }
}

// Initialize game when DOM is ready
if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', () => new HoldSantaGame());
} else {
    new HoldSantaGame();
}


// Snow Effect
function createSnowflakes() {
    const snowContainer = document.createElement('div');
    snowContainer.className = 'snow-container';
    document.body.appendChild(snowContainer);
    
    function createSnowflake() {
        const snowflake = document.createElement('div');
        snowflake.className = 'snowflake';
        snowflake.textContent = '●';
        
        // Random horizontal position (keep within viewport)
        snowflake.style.left = (5 + Math.random() * 90) + 'vw';
        
        // Random size (0.5em to 1.2em)
        const size = 0.5 + Math.random() * 0.7;
        snowflake.style.fontSize = size + 'em';
        
        // Random animation duration (15s to 25s)
        const duration = 15 + Math.random() * 10;
        snowflake.style.animationDuration = duration + 's';
        snowflake.style.setProperty('--duration', duration + 's');
        
        // Random delay
        snowflake.style.animationDelay = Math.random() * 5 + 's';
        
        // Random opacity
        snowflake.style.opacity = 0.5 + Math.random() * 0.5;
        
        snowContainer.appendChild(snowflake);
        
        // Remove after animation completes (duration + fade time)
        setTimeout(() => {
            snowflake.remove();
        }, (duration + 1) * 1000);
    }
    
    // Create initial snowflakes (reduced to 20 for better performance)
    for (let i = 0; i < 20; i++) {
        setTimeout(() => createSnowflake(), i * 400);
    }
    
    // Continuously create new snowflakes (reduced frequency)
    setInterval(createSnowflake, 1000);
}

// Start snow effect when page loads
if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', createSnowflakes);
} else {
    createSnowflakes();
}
