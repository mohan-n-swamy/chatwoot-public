#!/usr/bin/env bash
# shellcheck disable=SC2029  # ssh commands intentionally expand variables client-side
# Deploy Chatwoot Community Edition to selfhost VPS
#
# Usage:
#   ./deploy.sh setup    — first-time setup (copy files, secrets, SSL, up)
#   ./deploy.sh update   — push new compose config + restart containers
#   ./deploy.sh status   — show container status + logs
#   ./deploy.sh db-backup — dump Postgres to timestamped file
#   ./deploy.sh ssl      — provision SSL cert for support.example.org
#
# Prerequisites:
#   - SSH access: ssh selfhost
#   - DNS: support.example.org → selfhost IP (Cloudflare DNS-only, not proxied)
#   - proxy-net + freshchat-bot_bot-network Docker networks exist

set -euo pipefail

REMOTE="selfhost"
REMOTE_DIR="/opt/chatwoot"
NGINX_CONF="/opt/nginx-proxy/nginx.conf"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

usage() {
    echo "Usage: $0 {setup|update|status|db-backup|ssl}"
    exit 1
}

cmd_setup() {
    echo "=== First-time Chatwoot setup on selfhost ==="

    # 1. Create directory + copy infra files (stock Docker Hub image, no git clone)
    echo ">>> Creating $REMOTE_DIR and copying files..."
    ssh "$REMOTE" "sudo mkdir -p $REMOTE_DIR && sudo chown \$(whoami) $REMOTE_DIR"
    scp "$SCRIPT_DIR/docker-compose.chatwoot.yml" "$REMOTE:$REMOTE_DIR/docker-compose.yml"
    scp "$SCRIPT_DIR/.env.example" "$REMOTE:$REMOTE_DIR/.env.example"

    # 2. Generate secrets if .env doesn't exist
    echo ">>> Generating secrets..."
    ssh "$REMOTE" "
        if [ ! -f $REMOTE_DIR/.env ]; then
            cp $REMOTE_DIR/.env.example $REMOTE_DIR/.env
            sed -i \"s/^SECRET_KEY_BASE=$/SECRET_KEY_BASE=\$(openssl rand -hex 64)/\" $REMOTE_DIR/.env
            sed -i \"s/^POSTGRES_PASSWORD=$/POSTGRES_PASSWORD=\$(openssl rand -hex 32)/\" $REMOTE_DIR/.env
            echo '>>> .env created with generated secrets.'
        else
            echo '>>> .env already exists, skipping.'
        fi
    "

    # 3. Append nginx config (if not already present)
    echo ">>> Updating nginx config..."
    ssh "$REMOTE" "
        if grep -q 'support.example.org' $NGINX_CONF 2>/dev/null; then
            echo '>>> nginx block already exists, skipping.'
        else
            # Insert before the closing } of the http block
            sudo cp $NGINX_CONF ${NGINX_CONF}.bak
            echo 'Backup saved to ${NGINX_CONF}.bak'
        fi
    "
    # Upload the nginx snippet
    scp "$SCRIPT_DIR/nginx-chatwoot.conf" "$REMOTE:/tmp/nginx-chatwoot.conf"
    ssh "$REMOTE" "
        if ! grep -q 'support.example.org' $NGINX_CONF 2>/dev/null; then
            # Insert before the last closing brace of the http block
            sudo sed -i '/^}/i \\' $NGINX_CONF
            sudo sed -i '/^}$/e cat /tmp/nginx-chatwoot.conf' $NGINX_CONF
            echo '>>> nginx block added.'
        fi
    "

    # 4. Start containers (postgres first, then web + sidekiq)
    echo ">>> Starting containers..."
    ssh "$REMOTE" "cd $REMOTE_DIR && docker compose -f docker-compose.yml up -d"

    # 5. Wait for postgres, then run DB setup
    echo ">>> Waiting for Postgres to be ready..."
    ssh "$REMOTE" "
        for i in \$(seq 1 30); do
            if docker exec chatwoot-postgres pg_isready -U chatwoot >/dev/null 2>&1; then
                echo 'Postgres ready.'
                break
            fi
            echo \"Waiting... (\$i/30)\"
            sleep 2
        done
    "
    echo ">>> Running database setup..."
    ssh "$REMOTE" "docker exec chatwoot-web bundle exec rails db:chatwoot_prepare"

    # 6. Restart nginx-proxy (FULL restart — nginx caches DNS at startup)
    echo ">>> Restarting nginx-proxy..."
    ssh "$REMOTE" "docker restart nginx-proxy"

    echo ""
    echo "=== Setup complete ==="
    echo ""
    echo "Next steps:"
    echo "  1. Run: $0 ssl                (provision SSL cert)"
    echo "  2. Visit https://support.example.org and create admin account"
    echo "  3. Generate encryption keys:"
    echo "     ssh selfhost 'docker exec chatwoot-web bundle exec rails db:encryption:init'"
    echo "  4. Paste AR_ENC_* values into $REMOTE_DIR/.env on selfhost"
    echo "  5. ssh selfhost 'cd $REMOTE_DIR && docker compose restart'"
    echo "  6. Back up .env to local encrypted vault (G-002 critical)"
}

cmd_ssl() {
    echo "=== Provisioning SSL for support.example.org ==="
    ssh "$REMOTE" "
        docker run --rm \
            -v /opt/nginx-proxy/certbot/conf:/etc/letsencrypt \
            -v /opt/nginx-proxy/certbot/www:/var/www/certbot \
            certbot/certbot certonly \
            --webroot -w /var/www/certbot \
            -d support.example.org \
            --non-interactive --agree-tos \
            -m staff1@ops.example.org
    "
    echo ">>> Restarting nginx-proxy to pick up new cert..."
    ssh "$REMOTE" "docker restart nginx-proxy"
    echo "=== SSL done ==="
}

cmd_update() {
    echo "=== Updating Chatwoot on selfhost ==="
    scp "$SCRIPT_DIR/docker-compose.chatwoot.yml" "$REMOTE:$REMOTE_DIR/docker-compose.yml"
    ssh "$REMOTE" "cd $REMOTE_DIR && docker compose -f docker-compose.yml pull && docker compose -f docker-compose.yml up -d"
    echo "=== Update complete ==="
}

cmd_status() {
    echo "=== Chatwoot container status ==="
    ssh "$REMOTE" "docker ps --filter 'name=chatwoot' --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'"
    echo ""
    echo "=== Last 20 log lines (web) ==="
    ssh "$REMOTE" "docker logs --tail 20 chatwoot-web 2>&1"
}

cmd_db_backup() {
    TIMESTAMP=$(date +%Y%m%d-%H%M%S)
    BACKUP_FILE="chatwoot_dev_${TIMESTAMP}.sql.gz"
    echo "=== Backing up Chatwoot Postgres → $BACKUP_FILE ==="
    ssh "$REMOTE" "docker exec chatwoot-postgres pg_dump -U chatwoot chatwoot_dev | gzip" > "$BACKUP_FILE"
    echo "=== Backup saved to $BACKUP_FILE ($(du -h "$BACKUP_FILE" | cut -f1)) ==="
}

case "${1:-}" in
    setup)     cmd_setup ;;
    ssl)       cmd_ssl ;;
    update)    cmd_update ;;
    status)    cmd_status ;;
    db-backup) cmd_db_backup ;;
    *)         usage ;;
esac
