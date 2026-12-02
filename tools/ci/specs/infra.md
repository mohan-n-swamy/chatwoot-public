# Spec: Chatwoot Infrastructure on selfhost VPS

## Goal

Create all files needed to run Chatwoot Community Edition as a Docker Compose stack on the selfhost VPS (Vultr). This is the dev/staging environment used for Weeks 1-6 of the migration. No Terraform, no AWS -- just Docker Compose, nginx, and a bootstrap script.

## Context

selfhost VPS specs:
- 2 vCPU, 3.3 GB RAM total, 2.3 GB swap, 94 GB disk (70 GB free)
- Ubuntu 24.04, Docker 28.2.2, Compose 2.37.1
- 17 containers already running (~1,400 MB used)
- SSH alias: `selfhost`
- Existing services: nginx-proxy (jwilder/nginx-proxy), freshchat-redis, freshchat-bot, various dashboards
- Existing network: `freshchat-net` (bridge, hosts freshchat-redis and other services)

RAM budget for new Chatwoot stack: ~1,328 MB total. Leaves ~572 MB headroom + 2.3 GB swap.

| Container | Memory limit |
|-----------|-------------|
| chatwoot-web | 600 MB |
| chatwoot-sidekiq | 300 MB |
| chatwoot-postgres | 300 MB |
| chatwoot-bot | 128 MB |

Redis is NOT a new container -- we reuse the existing `freshchat-redis` on database 1 (freshchat-bot uses database 0).

## Files to Create

### 1. `infra/selfhost/docker-compose.chatwoot.yml`

Docker Compose file for the full Chatwoot stack. Requirements:

```yaml
version: '3.8'

services:
  chatwoot-web:
    image: chatwoot/chatwoot:v4.12.0
    container_name: chatwoot-web
    restart: unless-stopped
    env_file: .env
    environment:
      - RAILS_ENV=development
      - NODE_ENV=development
      - SECRET_KEY_BASE=${SECRET_KEY_BASE}
      - FRONTEND_URL=https://support.example.org
      - DEFAULT_LOCALE=en
      - FORCE_SSL=false
      - ENABLE_ACCOUNT_SIGNUP=false
      # Database
      - POSTGRES_HOST=chatwoot-postgres
      - POSTGRES_PORT=5432
      - POSTGRES_DATABASE=chatwoot_dev
      - POSTGRES_USERNAME=chatwoot
      - POSTGRES_PASSWORD=${POSTGRES_PASSWORD}
      # Redis -- reuse existing freshchat-redis on database 1
      - REDIS_URL=redis://freshchat-redis:6379/1
      # Active Record Encryption (required by Chatwoot)
      - ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY=${AR_ENC_PRIMARY}
      - ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY=${AR_ENC_DETERMINISTIC}
      - ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT=${AR_ENC_SALT}
      # Observability
      - SENTRY_DSN=${SENTRY_DSN}
      - LOG_LEVEL=info
      - LOGRAGE_ENABLED=true
      # WhatsApp (test number for dev)
      - WHATSAPP_CLOUD_API_URL=https://graph.facebook.com/v18.0
    volumes:
      - chatwoot-storage:/app/storage
    networks:
      - chatwoot-net
      - freshchat-net
    depends_on:
      chatwoot-postgres:
        condition: service_healthy
    deploy:
      resources:
        limits:
          memory: 600M
    expose:
      - "3000"
    healthcheck:
      test: ["CMD-SHELL", "curl -sf http://localhost:3000/health || exit 1"]
      interval: 30s
      timeout: 10s
      retries: 5
      start_period: 120s

  chatwoot-sidekiq:
    image: chatwoot/chatwoot:v4.12.0
    container_name: chatwoot-sidekiq
    restart: unless-stopped
    command: bundle exec sidekiq -C config/sidekiq.yml
    env_file: .env
    environment:
      - RAILS_ENV=development
      - POSTGRES_HOST=chatwoot-postgres
      - POSTGRES_PORT=5432
      - POSTGRES_DATABASE=chatwoot_dev
      - POSTGRES_USERNAME=chatwoot
      - POSTGRES_PASSWORD=${POSTGRES_PASSWORD}
      - REDIS_URL=redis://freshchat-redis:6379/1
      - SECRET_KEY_BASE=${SECRET_KEY_BASE}
      - ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY=${AR_ENC_PRIMARY}
      - ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY=${AR_ENC_DETERMINISTIC}
      - ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT=${AR_ENC_SALT}
      - SENTRY_DSN=${SENTRY_DSN}
    volumes:
      - chatwoot-storage:/app/storage
    networks:
      - chatwoot-net
      - freshchat-net
    depends_on:
      chatwoot-postgres:
        condition: service_healthy
    deploy:
      resources:
        limits:
          memory: 300M
    healthcheck:
      test: ["CMD-SHELL", "pgrep -f sidekiq || exit 1"]
      interval: 30s
      timeout: 10s
      retries: 3
      start_period: 60s

  chatwoot-postgres:
    image: pgvector/pgvector:pg16
    container_name: chatwoot-postgres
    restart: unless-stopped
    environment:
      - POSTGRES_USER=chatwoot
      - POSTGRES_PASSWORD=${POSTGRES_PASSWORD}
      - POSTGRES_DB=chatwoot_dev
    volumes:
      - chatwoot-pg-data:/var/lib/postgresql/data
    networks:
      - chatwoot-net
    deploy:
      resources:
        limits:
          memory: 300M
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U chatwoot -d chatwoot_dev"]
      interval: 10s
      timeout: 5s
      retries: 5
      start_period: 30s

  chatwoot-bot:
    build:
      context: ../../chatwoot-bot
      dockerfile: deploy/Dockerfile
    container_name: chatwoot-bot
    restart: unless-stopped
    environment:
      - CHATWOOT_API_URL=http://chatwoot-web:3000
      - CHATWOOT_BOT_TOKEN=${BOT_TOKEN}
      - HMAC_SECRET=${BOT_HMAC_SECRET}
      - SENTRY_DSN=${SENTRY_DSN}
    networks:
      - chatwoot-net
    deploy:
      resources:
        limits:
          memory: 128M
    healthcheck:
      test: ["CMD-SHELL", "curl -sf http://localhost:8000/health || exit 1"]
      interval: 30s
      timeout: 5s
      retries: 3
      start_period: 15s

volumes:
  chatwoot-storage:
  chatwoot-pg-data:

networks:
  chatwoot-net:
    driver: bridge
  freshchat-net:
    external: true
```

Key details:
- `chatwoot-web` exposes port 3000 internally (nginx proxies from outside).
- `chatwoot-web` and `chatwoot-sidekiq` both join `freshchat-net` to reach `freshchat-redis`.
- `chatwoot-postgres` uses `pgvector/pgvector:pg16` (Chatwoot needs pgvector for embeddings).
- `chatwoot-bot` is a build target, not an image pull. Context path points to the chatwoot-bot repo. It will fail to build until the bot repo exists -- that is expected. Comment in the file: "Uncomment after chatwoot-bot repo is created."
- All services have healthchecks.
- `chatwoot-web` depends on `chatwoot-postgres` with `condition: service_healthy`.
- `chatwoot-sidekiq` depends on `chatwoot-postgres` with `condition: service_healthy`.
- The `chatwoot-bot` service should be commented out initially (it won't build until the bot repo exists). Add a comment: `# Uncomment after NorthstarOps/chatwoot-bot repo exists`.

### 2. `infra/selfhost/.env.example`

Template with every required environment variable. Values are placeholder descriptions, NOT real secrets.

```env
# Chatwoot selfhost VPS Environment Variables
# Copy to .env and fill in real values. NEVER commit .env to git.

# --- Rails ---
SECRET_KEY_BASE=generate-with-openssl-rand-hex-64

# --- PostgreSQL ---
POSTGRES_PASSWORD=generate-with-openssl-rand-hex-32

# --- Active Record Encryption ---
# Generate all three with: docker compose run --rm chatwoot-web bundle exec rails db:encryption:init
# Copy the output values here.
AR_ENC_PRIMARY=generate-with-rails-db-encryption-init
AR_ENC_DETERMINISTIC=generate-with-rails-db-encryption-init
AR_ENC_SALT=generate-with-rails-db-encryption-init

# --- Sentry ---
SENTRY_DSN=https://your-sentry-dsn@sentry.io/project-id

# --- Bot (fill after creating AgentBot in Chatwoot UI) ---
BOT_TOKEN=create-in-chatwoot-admin-agent-bots
BOT_HMAC_SECRET=auto-generated-when-agent-bot-is-created
```

### 3. `infra/selfhost/nginx-chatwoot.conf`

Nginx reverse proxy configuration for `support.example.org`. This file gets copied to `/etc/nginx/sites-enabled/` on the VPS.

```nginx
# Chatwoot reverse proxy -- support.example.org
# Place at: /etc/nginx/sites-enabled/support.example.org

upstream chatwoot_backend {
    server chatwoot-web:3000;
}

server {
    listen 80;
    server_name support.example.org;
    return 301 https://$host$request_uri;
}

server {
    listen 443 ssl;
    server_name support.example.org;

    ssl_certificate /etc/letsencrypt/live/support.example.org/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/support.example.org/privkey.pem;

    # SSL settings
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers HIGH:!aNULL:!MD5;
    ssl_prefer_server_ciphers on;

    # Max upload size (for attachments)
    client_max_body_size 50M;

    # Proxy timeouts
    proxy_connect_timeout 60s;
    proxy_send_timeout 60s;
    proxy_read_timeout 60s;

    location / {
        proxy_pass http://chatwoot_backend;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }

    # ActionCable websocket (Chatwoot real-time updates)
    location /cable {
        proxy_pass http://chatwoot_backend/cable;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
```

Key details:
- HTTP 80 redirects to HTTPS 443.
- WebSocket support for `/cable` (ActionCable, used by Chatwoot for real-time updates).
- `client_max_body_size 50M` for file attachments.
- SSL certs from Let's Encrypt (certbot).
- The upstream `chatwoot-web:3000` works because nginx-proxy is on the same Docker network.

**Important:** The existing nginx-proxy on selfhost uses jwilder/nginx-proxy with VIRTUAL_HOST labels. Check whether the existing proxy auto-generates configs from container labels. If yes, this manual nginx config may conflict. The setup script should detect the proxy type and configure accordingly.

The setup script should handle both scenarios:
1. If jwilder/nginx-proxy is in use: add `VIRTUAL_HOST=support.example.org` and `LETSENCRYPT_HOST=support.example.org` labels to the chatwoot-web service in docker-compose instead of using this manual config.
2. If manual nginx is in use: copy this config file.

Add a check in setup.sh and a comment in the compose file.

### 4. `infra/selfhost/setup.sh`

Bootstrap script that prepares the VPS for Chatwoot. Run once on initial setup.

```bash
#!/usr/bin/env bash
set -euo pipefail

# Chatwoot selfhost VPS Setup Script
# Run this once on the VPS to prepare for docker-compose up.
#
# Prerequisites:
#   - Docker and Docker Compose installed
#   - SSH access to the VPS
#   - DNS A record for support.example.org pointing to VPS IP
#
# Usage: ssh selfhost "bash -s" < setup.sh

INSTALL_DIR="/opt/chatwoot"
ENV_FILE="$INSTALL_DIR/.env"
COMPOSE_FILE="$INSTALL_DIR/infra/selfhost/docker-compose.chatwoot.yml"

echo "=== Chatwoot selfhost VPS Setup ==="

# 1. Create directory structure
echo "[1/7] Creating directories..."
sudo mkdir -p "$INSTALL_DIR"
sudo chown "$(whoami):$(whoami)" "$INSTALL_DIR"

# 2. Check Docker is running
echo "[2/7] Checking Docker..."
if ! docker info > /dev/null 2>&1; then
    echo "ERROR: Docker is not running. Start Docker first."
    exit 1
fi

# 3. Check freshchat-net network exists (we join it for Redis access)
echo "[3/7] Checking freshchat-net network..."
if ! docker network inspect freshchat-net > /dev/null 2>&1; then
    echo "ERROR: freshchat-net network not found."
    echo "This network must exist (it hosts freshchat-redis)."
    echo "Create it with: docker network create freshchat-net"
    exit 1
fi

# 4. Check freshchat-redis is running
echo "[4/7] Checking freshchat-redis..."
if ! docker inspect freshchat-redis > /dev/null 2>&1; then
    echo "WARNING: freshchat-redis container not found."
    echo "Chatwoot needs Redis. Either start freshchat-redis or update REDIS_URL in .env."
fi

# 5. Generate .env if it doesn't exist
echo "[5/7] Generating .env..."
if [ -f "$ENV_FILE" ]; then
    echo ".env already exists at $ENV_FILE -- skipping generation."
    echo "Delete it manually and re-run if you want fresh secrets."
else
    SECRET_KEY_BASE=$(openssl rand -hex 64)
    POSTGRES_PASSWORD=$(openssl rand -hex 32)

    cat > "$ENV_FILE" <<ENVEOF
# Chatwoot .env -- generated by setup.sh on $(date -u +%Y-%m-%dT%H:%M:%SZ)
# BACK THIS UP. If you lose AR_ENC_* keys, the database becomes unreadable.

SECRET_KEY_BASE=$SECRET_KEY_BASE
POSTGRES_PASSWORD=$POSTGRES_PASSWORD

# Active Record Encryption keys
# These are PLACEHOLDER values. Generate real ones after first boot:
#   docker compose -f $COMPOSE_FILE run --rm chatwoot-web bundle exec rails db:encryption:init
# Then paste the output here and restart.
AR_ENC_PRIMARY=PLACEHOLDER-run-rails-db-encryption-init
AR_ENC_DETERMINISTIC=PLACEHOLDER-run-rails-db-encryption-init
AR_ENC_SALT=PLACEHOLDER-run-rails-db-encryption-init

# Sentry (optional for dev)
SENTRY_DSN=

# Bot tokens (fill after creating AgentBot in Chatwoot UI)
BOT_TOKEN=
BOT_HMAC_SECRET=
ENVEOF

    chmod 600 "$ENV_FILE"
    echo ".env created at $ENV_FILE"
    echo ""
    echo "IMPORTANT: After first boot, generate AR encryption keys:"
    echo "  docker compose -f $COMPOSE_FILE run --rm chatwoot-web bundle exec rails db:encryption:init"
    echo "  Then update AR_ENC_* values in $ENV_FILE and restart."
fi

# 6. SSL certificate via certbot
echo "[6/7] SSL certificate..."
DOMAIN="support.example.org"
if [ -f "/etc/letsencrypt/live/$DOMAIN/fullchain.pem" ]; then
    echo "SSL cert for $DOMAIN already exists."
else
    echo "Requesting SSL cert for $DOMAIN..."
    if command -v certbot > /dev/null 2>&1; then
        sudo certbot certonly --standalone -d "$DOMAIN" --non-interactive --agree-tos -m staff1@ops.example.org
        echo "SSL cert obtained."
    else
        echo "WARNING: certbot not installed. Install with:"
        echo "  sudo apt install certbot"
        echo "Then run: sudo certbot certonly --standalone -d $DOMAIN"
    fi
fi

# 7. Check RAM availability
echo "[7/7] Checking RAM..."
FREE_MB=$(free -m | awk '/^Mem:/ {print $7}')
echo "Available RAM: ${FREE_MB} MB"
if [ "$FREE_MB" -lt 1400 ]; then
    echo "WARNING: Less than 1,400 MB available. Chatwoot needs ~1,328 MB."
    echo "Consider stopping non-essential containers first."
    echo "Current containers: $(docker ps --format '{{.Names}}' | wc -l)"
else
    echo "RAM looks sufficient."
fi

echo ""
echo "=== Setup complete ==="
echo ""
echo "Next steps:"
echo "  1. Clone this repo to $INSTALL_DIR"
echo "  2. Generate AR encryption keys (see above)"
echo "  3. Start Chatwoot:"
echo "     cd $INSTALL_DIR"
echo "     docker compose -f infra/selfhost/docker-compose.chatwoot.yml up -d"
echo "  4. Run database setup:"
echo "     docker compose -f infra/selfhost/docker-compose.chatwoot.yml exec chatwoot-web bundle exec rails db:chatwoot_prepare"
echo "  5. Create admin account:"
echo "     docker compose -f infra/selfhost/docker-compose.chatwoot.yml exec chatwoot-web bundle exec rails console"
echo "     Then: SuperAdmin.create!(email: 'staff1@ops.example.org', password: '<password>')"
echo "  6. Visit https://support.example.org"
echo "  7. Run smoke test: bash infra/selfhost/smoke-test.sh"
```

The script must:
- Be idempotent (safe to run multiple times).
- Not overwrite existing `.env`.
- Generate `SECRET_KEY_BASE` and `POSTGRES_PASSWORD` automatically.
- Warn (not fail) if certbot or freshchat-redis is missing.
- Check RAM and warn if tight.
- Print clear next-step instructions.

### 5. `infra/selfhost/smoke-test.sh`

Post-deploy smoke test that verifies all containers are up and healthy.

```bash
#!/usr/bin/env bash
set -euo pipefail

# Chatwoot Smoke Test
# Run after docker compose up to verify the stack is healthy.
#
# Usage: bash infra/selfhost/smoke-test.sh
#
# Exit codes: 0 = all pass, 1 = one or more failures

COMPOSE_FILE="infra/selfhost/docker-compose.chatwoot.yml"
PASS=0
FAIL=0

check() {
    local name="$1"
    local cmd="$2"
    printf "  %-30s " "$name"
    if eval "$cmd" > /dev/null 2>&1; then
        echo "PASS"
        ((PASS++))
    else
        echo "FAIL"
        ((FAIL++))
    fi
}

echo "=== Chatwoot Smoke Test ==="
echo ""

# 1. Container status
echo "[Containers]"
check "chatwoot-web running" "docker inspect -f '{{.State.Running}}' chatwoot-web 2>/dev/null | grep -q true"
check "chatwoot-sidekiq running" "docker inspect -f '{{.State.Running}}' chatwoot-sidekiq 2>/dev/null | grep -q true"
check "chatwoot-postgres running" "docker inspect -f '{{.State.Running}}' chatwoot-postgres 2>/dev/null | grep -q true"
check "freshchat-redis running" "docker inspect -f '{{.State.Running}}' freshchat-redis 2>/dev/null | grep -q true"

# 2. Health checks
echo ""
echo "[Health]"
check "chatwoot-web healthy" "docker inspect -f '{{.State.Health.Status}}' chatwoot-web 2>/dev/null | grep -q healthy"
check "chatwoot-postgres healthy" "docker inspect -f '{{.State.Health.Status}}' chatwoot-postgres 2>/dev/null | grep -q healthy"
check "chatwoot-sidekiq healthy" "docker inspect -f '{{.State.Health.Status}}' chatwoot-sidekiq 2>/dev/null | grep -q healthy"

# 3. Port / endpoint checks
echo ""
echo "[Endpoints]"
check "web responds on :3000" "docker exec chatwoot-web curl -sf http://localhost:3000/health"
check "postgres accepts connections" "docker exec chatwoot-postgres pg_isready -U chatwoot -d chatwoot_dev"
check "redis db 1 reachable" "docker exec freshchat-redis redis-cli -n 1 ping | grep -q PONG"

# 4. Network checks
echo ""
echo "[Networks]"
check "chatwoot-net exists" "docker network inspect chatwoot-net"
check "freshchat-net exists" "docker network inspect freshchat-net"
check "web on chatwoot-net" "docker inspect chatwoot-web --format='{{json .NetworkSettings.Networks}}' | grep -q chatwoot-net"
check "web on freshchat-net" "docker inspect chatwoot-web --format='{{json .NetworkSettings.Networks}}' | grep -q freshchat-net"

# 5. Volume checks
echo ""
echo "[Volumes]"
check "chatwoot-storage volume" "docker volume inspect ops_host_chatwoot-storage 2>/dev/null || docker volume inspect chatwoot-storage"
check "chatwoot-pg-data volume" "docker volume inspect ops_host_chatwoot-pg-data 2>/dev/null || docker volume inspect chatwoot-pg-data"

# 6. Memory usage
echo ""
echo "[Resources]"
echo "  Container memory usage:"
docker stats --no-stream --format "    {{.Name}}: {{.MemUsage}}" chatwoot-web chatwoot-sidekiq chatwoot-postgres 2>/dev/null || echo "    (could not read stats)"
echo ""
FREE_MB=$(free -m | awk '/^Mem:/ {print $7}')
echo "  System available RAM: ${FREE_MB} MB"
if [ "$FREE_MB" -lt 200 ]; then
    echo "  WARNING: Very low RAM. Consider stopping non-essential containers."
fi

# Summary
echo ""
echo "=== Results: $PASS passed, $FAIL failed ==="
if [ "$FAIL" -gt 0 ]; then
    echo "Some checks failed. Review output above."
    exit 1
else
    echo "All checks passed."
    exit 0
fi
```

## Constraints

- Total memory for all new containers must not exceed ~1,400 MB.
- Redis is shared: `freshchat-redis` on database 1. Do NOT create a new Redis container.
- The `freshchat-net` Docker network is external -- it must already exist.
- The `chatwoot-bot` service should be commented out in the compose file until the bot repo is created.
- No Terraform in this spec. AWS infrastructure is Phase 2 (Week 6-7), handled separately.
- All secrets go in `.env`, never in the compose file or committed to git.
- The `pgvector/pgvector:pg16` image is required (Chatwoot uses pgvector for embeddings).
- Chatwoot version: `v4.12.0` (pin to exact tag, do not use `latest`).

## Database Setup

After `docker compose up -d`, the database must be initialized. This is NOT automated in the compose file -- it requires manual execution:

```bash
# Prepare database (creates tables, runs migrations)
docker compose -f infra/selfhost/docker-compose.chatwoot.yml exec chatwoot-web bundle exec rails db:chatwoot_prepare

# Generate Active Record Encryption keys
docker compose -f infra/selfhost/docker-compose.chatwoot.yml run --rm chatwoot-web bundle exec rails db:encryption:init
# Copy the three key values into .env, then restart:
docker compose -f infra/selfhost/docker-compose.chatwoot.yml restart

# Create SuperAdmin
docker compose -f infra/selfhost/docker-compose.chatwoot.yml exec chatwoot-web bundle exec rails console
# In console: SuperAdmin.create!(email: 'staff1@ops.example.org', password: 'changeme')
```

Document these steps in setup.sh output and in comments in docker-compose.chatwoot.yml.

## DNS

Add an A record for `support.example.org` pointing to the selfhost VPS IP address. This must be done manually in the DNS provider before running setup.sh (certbot needs it for certificate validation).

## Asset Precompilation

If Chatwoot runs in `development` mode, Vite serves assets on-the-fly. If switched to `production`, run:

```bash
NODE_OPTIONS="--max-old-space-size=512" docker compose exec chatwoot-web bundle exec rails assets:precompile
```

This caps Node memory at 512 MB to avoid OOM on the 3.3 GB VPS.

## Definition of Done

All of these must be true:

1. `infra/selfhost/docker-compose.chatwoot.yml` exists and is valid YAML (`docker compose config` passes).
2. `infra/selfhost/.env.example` exists with all required variables documented.
3. `infra/selfhost/nginx-chatwoot.conf` exists with HTTPS + WebSocket proxy config.
4. `infra/selfhost/setup.sh` exists, is executable, and is idempotent.
5. `infra/selfhost/smoke-test.sh` exists and is executable.
6. `chatwoot-web`, `chatwoot-sidekiq`, and `chatwoot-postgres` containers start without errors (bot is commented out).
7. `chatwoot-web` health check passes (responds on `/health`).
8. `chatwoot-postgres` health check passes (`pg_isready`).
9. Redis on database 1 is reachable from `chatwoot-web` and `chatwoot-sidekiq`.
10. `smoke-test.sh` exits 0 after successful deploy.
11. No secrets are committed to git (`.env` is in `.gitignore`).
12. Total memory usage of new containers is under 1,400 MB.

## Files Summary

| File | Description |
|------|-------------|
| `infra/selfhost/docker-compose.chatwoot.yml` | Docker Compose for Chatwoot stack |
| `infra/selfhost/.env.example` | Environment variable template |
| `infra/selfhost/nginx-chatwoot.conf` | Nginx reverse proxy config |
| `infra/selfhost/setup.sh` | One-time VPS bootstrap script |
| `infra/selfhost/smoke-test.sh` | Post-deploy health verification |
