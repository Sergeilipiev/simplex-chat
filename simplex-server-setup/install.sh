#!/bin/bash
#
# SimpleX Server Installation Script for safty.link
# Ubuntu 24.04 + Docker
#
set -e

# ============== CONFIGURATION ==============
DOMAIN="safty.link"
SMP_SUBDOMAIN="smp"
XFTP_SUBDOMAIN="xftp"
TURN_SUBDOMAIN="turn"

# Passwords (CHANGE THESE!)
SMP_PASSWORD="$(openssl rand -base64 24 | tr -dc 'a-zA-Z0-9' | head -c 32)"
XFTP_PASSWORD="$(openssl rand -base64 24 | tr -dc 'a-zA-Z0-9' | head -c 32)"
TURN_USER="simplexuser"
TURN_PASSWORD="$(openssl rand -base64 24 | tr -dc 'a-zA-Z0-9' | head -c 32)"
CONTROL_ADMIN_PASSWORD="$(openssl rand -base64 24 | tr -dc 'a-zA-Z0-9' | head -c 32)"
CONTROL_USER_PASSWORD="$(openssl rand -base64 24 | tr -dc 'a-zA-Z0-9' | head -c 32)"

# Storage
XFTP_QUOTA="100gb"

# Non-standard ports
SMP_PORT=15223
SMP_WS_PORT=18443
XFTP_PORT=18444
TURN_PORT=15349
TURN_ALT_PORT=18445
TURN_MIN_PORT=40000
TURN_MAX_PORT=50000

# Installation directory
INSTALL_DIR="/opt/simplex"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# ============================================

log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

check_root() {
    if [[ $EUID -ne 0 ]]; then
        log_error "This script must be run as root"
        exit 1
    fi
}

check_ubuntu() {
    if ! grep -q "Ubuntu" /etc/os-release 2>/dev/null; then
        log_warn "This script is designed for Ubuntu. Proceeding anyway..."
    fi
}

install_dependencies() {
    log_info "Installing dependencies..."
    apt update
    apt install -y \
        apt-transport-https \
        ca-certificates \
        curl \
        gnupg \
        lsb-release \
        openssl \
        ufw
}

install_docker() {
    if command -v docker &> /dev/null; then
        log_info "Docker already installed"
        return
    fi

    log_info "Installing Docker..."

    # Add Docker's official GPG key
    install -m 0755 -d /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
    chmod a+r /etc/apt/keyrings/docker.asc

    # Add repository
    echo \
      "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu \
      $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}") stable" | \
      tee /etc/apt/sources.list.d/docker.list > /dev/null

    apt update
    apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

    systemctl enable docker
    systemctl start docker

    log_success "Docker installed"
}

setup_directories() {
    log_info "Creating directories..."

    mkdir -p ${INSTALL_DIR}/{smp,xftp,coturn}
    mkdir -p ${INSTALL_DIR}/smp/{config,logs}
    mkdir -p ${INSTALL_DIR}/xftp/{config,logs,files}
    mkdir -p ${INSTALL_DIR}/coturn/{config,certs}

    chmod -R 755 ${INSTALL_DIR}
}

setup_firewall() {
    log_info "Configuring firewall..."

    # Enable UFW if not enabled
    ufw --force enable

    # SSH (keep existing)
    ufw allow ssh

    # HTTP/HTTPS for certificates
    ufw allow 80/tcp
    ufw allow 443/tcp

    # SMP Server
    ufw allow ${SMP_PORT}/tcp
    ufw allow ${SMP_WS_PORT}/tcp

    # XFTP Server
    ufw allow ${XFTP_PORT}/tcp

    # TURN/STUN
    ufw allow ${TURN_PORT}/tcp
    ufw allow ${TURN_PORT}/udp
    ufw allow ${TURN_ALT_PORT}/tcp
    ufw allow ${TURN_ALT_PORT}/udp
    ufw allow ${TURN_MIN_PORT}:${TURN_MAX_PORT}/tcp
    ufw allow ${TURN_MIN_PORT}:${TURN_MAX_PORT}/udp

    ufw reload
    log_success "Firewall configured"
}

install_certbot() {
    log_info "Installing Certbot..."
    apt install -y certbot
}

obtain_certificates() {
    log_info "Obtaining SSL certificates..."

    local domains=(
        "${SMP_SUBDOMAIN}.${DOMAIN}"
        "${XFTP_SUBDOMAIN}.${DOMAIN}"
        "${TURN_SUBDOMAIN}.${DOMAIN}"
    )

    for domain in "${domains[@]}"; do
        if [[ ! -d "/etc/letsencrypt/live/${domain}" ]]; then
            log_info "Obtaining certificate for ${domain}..."
            certbot certonly --standalone \
                --non-interactive \
                --agree-tos \
                --email "admin@${DOMAIN}" \
                -d "${domain}" || log_warn "Failed to obtain cert for ${domain}"
        else
            log_info "Certificate for ${domain} already exists"
        fi
    done

    # Copy TURN certificates
    if [[ -d "/etc/letsencrypt/live/${TURN_SUBDOMAIN}.${DOMAIN}" ]]; then
        cp "/etc/letsencrypt/live/${TURN_SUBDOMAIN}.${DOMAIN}/fullchain.pem" "${INSTALL_DIR}/coturn/certs/cert.pem"
        cp "/etc/letsencrypt/live/${TURN_SUBDOMAIN}.${DOMAIN}/privkey.pem" "${INSTALL_DIR}/coturn/certs/key.pem"
        chmod 644 ${INSTALL_DIR}/coturn/certs/*.pem
    fi
}

create_docker_compose() {
    log_info "Creating Docker Compose configuration..."

    cat > ${INSTALL_DIR}/docker-compose.yml << EOF
name: simplex-servers

services:
  # ========== SMP SERVER (Messaging) ==========
  smp-server:
    image: simplexchat/smp-server:latest
    container_name: simplex-smp
    restart: unless-stopped
    environment:
      ADDR: ${SMP_SUBDOMAIN}.${DOMAIN}
      PASS: ${SMP_PASSWORD}
    ports:
      - "${SMP_PORT}:5223"
      - "${SMP_WS_PORT}:443"
    volumes:
      - ./smp/config:/etc/opt/simplex:z
      - ./smp/logs:/var/opt/simplex:z
    healthcheck:
      test: ["CMD", "nc", "-z", "localhost", "5223"]
      interval: 30s
      timeout: 10s
      retries: 3

  # ========== XFTP SERVER (File Transfer) ==========
  xftp-server:
    image: simplexchat/xftp-server:latest
    container_name: simplex-xftp
    restart: unless-stopped
    environment:
      ADDR: ${XFTP_SUBDOMAIN}.${DOMAIN}
      QUOTA: ${XFTP_QUOTA}
      PASS: ${XFTP_PASSWORD}
    ports:
      - "${XFTP_PORT}:443"
    volumes:
      - ./xftp/config:/etc/opt/simplex-xftp:z
      - ./xftp/logs:/var/opt/simplex-xftp:z
      - ./xftp/files:/srv/xftp:z
    healthcheck:
      test: ["CMD", "nc", "-z", "localhost", "443"]
      interval: 30s
      timeout: 10s
      retries: 3

  # ========== COTURN (TURN/STUN for WebRTC Calls) ==========
  coturn:
    image: coturn/coturn:latest
    container_name: simplex-coturn
    restart: unless-stopped
    network_mode: host
    volumes:
      - ./coturn/config/turnserver.conf:/etc/turnserver.conf:ro
      - ./coturn/certs:/etc/coturn/certs:ro
    command: ["-c", "/etc/turnserver.conf"]
EOF

    log_success "Docker Compose file created"
}

create_coturn_config() {
    log_info "Creating Coturn configuration..."

    # Get external IP
    EXTERNAL_IP=$(curl -s https://api.ipify.org || curl -s https://ifconfig.me || echo "")

    cat > ${INSTALL_DIR}/coturn/config/turnserver.conf << EOF
# Coturn configuration for SimpleX - safty.link
# Non-standard ports configuration

# Listening ports
listening-port=${TURN_PORT}
tls-listening-port=${TURN_PORT}
alt-tls-listening-port=${TURN_ALT_PORT}

# Relay ports range
min-port=${TURN_MIN_PORT}
max-port=${TURN_MAX_PORT}

# Use fingerprint in TURN messages
fingerprint

# Long-term credentials
lt-cred-mech

# User credentials
user=${TURN_USER}:${TURN_PASSWORD}

# Server identification
server-name=${TURN_SUBDOMAIN}.${DOMAIN}
realm=${TURN_SUBDOMAIN}.${DOMAIN}

# TLS certificates
cert=/etc/coturn/certs/cert.pem
pkey=/etc/coturn/certs/key.pem

# DH parameters
dh2066

# Logging
syslog
verbose

# Security
no-tlsv1
no-tlsv1_1
no-multicast-peers
no-cli

# External IP (for NAT)
$([ -n "$EXTERNAL_IP" ] && echo "external-ip=${EXTERNAL_IP}")

# Disable TCP relay (only UDP for media)
# no-tcp-relay

# Allow loopback for testing
# no-loopback-peers
EOF

    log_success "Coturn configuration created"
}

create_env_file() {
    log_info "Creating environment file..."

    cat > ${INSTALL_DIR}/.env << EOF
# SimpleX Server Configuration for safty.link
# Generated: $(date)

# Domain settings
DOMAIN=${DOMAIN}
SMP_SUBDOMAIN=${SMP_SUBDOMAIN}
XFTP_SUBDOMAIN=${XFTP_SUBDOMAIN}
TURN_SUBDOMAIN=${TURN_SUBDOMAIN}

# Ports
SMP_PORT=${SMP_PORT}
SMP_WS_PORT=${SMP_WS_PORT}
XFTP_PORT=${XFTP_PORT}
TURN_PORT=${TURN_PORT}
TURN_ALT_PORT=${TURN_ALT_PORT}
TURN_MIN_PORT=${TURN_MIN_PORT}
TURN_MAX_PORT=${TURN_MAX_PORT}

# Passwords (KEEP SECURE!)
SMP_PASSWORD=${SMP_PASSWORD}
XFTP_PASSWORD=${XFTP_PASSWORD}
TURN_USER=${TURN_USER}
TURN_PASSWORD=${TURN_PASSWORD}
CONTROL_ADMIN_PASSWORD=${CONTROL_ADMIN_PASSWORD}
CONTROL_USER_PASSWORD=${CONTROL_USER_PASSWORD}

# Storage
XFTP_QUOTA=${XFTP_QUOTA}
EOF

    chmod 600 ${INSTALL_DIR}/.env
    log_success "Environment file created"
}

create_management_scripts() {
    log_info "Creating management scripts..."

    # Start script
    cat > ${INSTALL_DIR}/start.sh << 'EOF'
#!/bin/bash
cd /opt/simplex
docker compose up -d
echo "SimpleX servers started"
docker compose ps
EOF
    chmod +x ${INSTALL_DIR}/start.sh

    # Stop script
    cat > ${INSTALL_DIR}/stop.sh << 'EOF'
#!/bin/bash
cd /opt/simplex
docker compose down
echo "SimpleX servers stopped"
EOF
    chmod +x ${INSTALL_DIR}/stop.sh

    # Restart script
    cat > ${INSTALL_DIR}/restart.sh << 'EOF'
#!/bin/bash
cd /opt/simplex
docker compose restart
echo "SimpleX servers restarted"
docker compose ps
EOF
    chmod +x ${INSTALL_DIR}/restart.sh

    # Status script
    cat > ${INSTALL_DIR}/status.sh << 'EOF'
#!/bin/bash
cd /opt/simplex
echo "=== Container Status ==="
docker compose ps
echo ""
echo "=== Logs (last 20 lines each) ==="
echo "--- SMP Server ---"
docker compose logs --tail=20 smp-server
echo ""
echo "--- XFTP Server ---"
docker compose logs --tail=20 xftp-server
echo ""
echo "--- Coturn ---"
docker compose logs --tail=20 coturn
EOF
    chmod +x ${INSTALL_DIR}/status.sh

    # Update script
    cat > ${INSTALL_DIR}/update.sh << 'EOF'
#!/bin/bash
cd /opt/simplex
echo "Pulling latest images..."
docker compose pull
echo "Restarting with new images..."
docker compose up -d
echo "Cleaning old images..."
docker image prune -f
echo "Update complete"
docker compose ps
EOF
    chmod +x ${INSTALL_DIR}/update.sh

    # Logs script
    cat > ${INSTALL_DIR}/logs.sh << 'EOF'
#!/bin/bash
cd /opt/simplex
docker compose logs -f "$@"
EOF
    chmod +x ${INSTALL_DIR}/logs.sh

    # Get addresses script
    cat > ${INSTALL_DIR}/get-addresses.sh << 'EOFSCRIPT'
#!/bin/bash
cd /opt/simplex
source .env

echo ""
echo "=============================================="
echo "     SimpleX Server Addresses for safty.link"
echo "=============================================="
echo ""

# Wait for fingerprints
sleep 2

SMP_FP=""
XFTP_FP=""

if [[ -f "./smp/config/fingerprint" ]]; then
    SMP_FP=$(cat ./smp/config/fingerprint)
fi

if [[ -f "./xftp/config/fingerprint" ]]; then
    XFTP_FP=$(cat ./xftp/config/fingerprint)
fi

echo "=== SMP Server (Messaging) ==="
if [[ -n "$SMP_FP" ]]; then
    echo "Fingerprint: ${SMP_FP}"
    echo "Address:     smp://${SMP_FP}:${SMP_PASSWORD}@${SMP_SUBDOMAIN}.${DOMAIN}:${SMP_PORT}"
else
    echo "Fingerprint: Not yet generated (start the server first)"
fi
echo ""

echo "=== XFTP Server (Files) ==="
if [[ -n "$XFTP_FP" ]]; then
    echo "Fingerprint: ${XFTP_FP}"
    echo "Address:     xftp://${XFTP_FP}:${XFTP_PASSWORD}@${XFTP_SUBDOMAIN}.${DOMAIN}:${XFTP_PORT}"
else
    echo "Fingerprint: Not yet generated (start the server first)"
fi
echo ""

echo "=== TURN/STUN Server (Calls) ==="
echo "STUN: stun:${TURN_SUBDOMAIN}.${DOMAIN}:${TURN_PORT}"
echo "TURN: turn:${TURN_USER}:${TURN_PASSWORD}@${TURN_SUBDOMAIN}.${DOMAIN}:${TURN_PORT}"
echo ""

echo "=============================================="
echo ""
echo "Configure these in SimpleX app:"
echo "Settings -> Network & Servers"
echo "=============================================="
EOFSCRIPT
    chmod +x ${INSTALL_DIR}/get-addresses.sh

    # Certificate renewal script
    cat > ${INSTALL_DIR}/renew-certs.sh << EOF
#!/bin/bash
certbot renew --quiet

# Copy renewed TURN certificates
if [[ -d "/etc/letsencrypt/live/${TURN_SUBDOMAIN}.${DOMAIN}" ]]; then
    cp "/etc/letsencrypt/live/${TURN_SUBDOMAIN}.${DOMAIN}/fullchain.pem" "${INSTALL_DIR}/coturn/certs/cert.pem"
    cp "/etc/letsencrypt/live/${TURN_SUBDOMAIN}.${DOMAIN}/privkey.pem" "${INSTALL_DIR}/coturn/certs/key.pem"
    chmod 644 ${INSTALL_DIR}/coturn/certs/*.pem

    # Restart coturn to pick up new certs
    cd ${INSTALL_DIR}
    docker compose restart coturn
fi

echo "Certificates renewed"
EOF
    chmod +x ${INSTALL_DIR}/renew-certs.sh

    log_success "Management scripts created"
}

setup_cron() {
    log_info "Setting up certificate renewal cron job..."

    # Add cron job for certificate renewal
    (crontab -l 2>/dev/null | grep -v "renew-certs.sh"; echo "0 3 * * 0 ${INSTALL_DIR}/renew-certs.sh >> /var/log/simplex-cert-renewal.log 2>&1") | crontab -

    log_success "Cron job configured"
}

create_credentials_file() {
    log_info "Creating credentials file..."

    cat > ${INSTALL_DIR}/CREDENTIALS.txt << EOF
==============================================================
       SimpleX Server Credentials for safty.link
       Generated: $(date)

       !!! KEEP THIS FILE SECURE !!!
==============================================================

DOMAIN: ${DOMAIN}

=== PORTS ===
SMP Server:    ${SMP_PORT} (TLS), ${SMP_WS_PORT} (WebSocket)
XFTP Server:   ${XFTP_PORT}
TURN/STUN:     ${TURN_PORT}, ${TURN_ALT_PORT}
TURN Relay:    ${TURN_MIN_PORT}-${TURN_MAX_PORT}

=== PASSWORDS ===
SMP Password:           ${SMP_PASSWORD}
XFTP Password:          ${XFTP_PASSWORD}
TURN User:              ${TURN_USER}
TURN Password:          ${TURN_PASSWORD}
Control Admin Password: ${CONTROL_ADMIN_PASSWORD}
Control User Password:  ${CONTROL_USER_PASSWORD}

=== DNS RECORDS REQUIRED ===
smp.${DOMAIN}   -> A record -> <SERVER_IP>
xftp.${DOMAIN}  -> A record -> <SERVER_IP>
turn.${DOMAIN}  -> A record -> <SERVER_IP>

=== SERVER ADDRESSES (after first start) ===
Run: ${INSTALL_DIR}/get-addresses.sh

=== MANAGEMENT COMMANDS ===
Start:   ${INSTALL_DIR}/start.sh
Stop:    ${INSTALL_DIR}/stop.sh
Restart: ${INSTALL_DIR}/restart.sh
Status:  ${INSTALL_DIR}/status.sh
Logs:    ${INSTALL_DIR}/logs.sh
Update:  ${INSTALL_DIR}/update.sh
Addresses: ${INSTALL_DIR}/get-addresses.sh

==============================================================
EOF

    chmod 600 ${INSTALL_DIR}/CREDENTIALS.txt
    log_success "Credentials file created"
}

start_services() {
    log_info "Starting SimpleX servers..."

    cd ${INSTALL_DIR}
    docker compose pull
    docker compose up -d

    log_info "Waiting for services to initialize..."
    sleep 10

    docker compose ps
    log_success "Services started"
}

print_summary() {
    echo ""
    echo -e "${GREEN}=============================================="
    echo "   SimpleX Server Installation Complete!"
    echo "==============================================${NC}"
    echo ""
    echo -e "${BLUE}Domain:${NC} ${DOMAIN}"
    echo ""
    echo -e "${BLUE}Ports:${NC}"
    echo "  SMP:        ${SMP_PORT}"
    echo "  XFTP:       ${XFTP_PORT}"
    echo "  TURN/STUN:  ${TURN_PORT}"
    echo ""
    echo -e "${BLUE}DNS Records Required:${NC}"
    echo "  smp.${DOMAIN}   -> A record -> $(curl -s https://api.ipify.org 2>/dev/null || echo '<SERVER_IP>')"
    echo "  xftp.${DOMAIN}  -> A record -> $(curl -s https://api.ipify.org 2>/dev/null || echo '<SERVER_IP>')"
    echo "  turn.${DOMAIN}  -> A record -> $(curl -s https://api.ipify.org 2>/dev/null || echo '<SERVER_IP>')"
    echo ""
    echo -e "${BLUE}Credentials saved to:${NC}"
    echo "  ${INSTALL_DIR}/CREDENTIALS.txt"
    echo ""
    echo -e "${BLUE}Get server addresses:${NC}"
    echo "  ${INSTALL_DIR}/get-addresses.sh"
    echo ""
    echo -e "${BLUE}Management:${NC}"
    echo "  Start:   ${INSTALL_DIR}/start.sh"
    echo "  Stop:    ${INSTALL_DIR}/stop.sh"
    echo "  Status:  ${INSTALL_DIR}/status.sh"
    echo "  Logs:    ${INSTALL_DIR}/logs.sh"
    echo "  Update:  ${INSTALL_DIR}/update.sh"
    echo ""
    echo -e "${YELLOW}IMPORTANT:${NC}"
    echo "1. Configure DNS records before obtaining certificates"
    echo "2. Run '${INSTALL_DIR}/get-addresses.sh' to get server addresses for clients"
    echo "3. Keep CREDENTIALS.txt secure!"
    echo ""
    echo "=============================================="
}

# ============== MAIN ==============

main() {
    echo ""
    echo "=============================================="
    echo "  SimpleX Server Installation for safty.link"
    echo "  Ubuntu 24.04 + Docker"
    echo "=============================================="
    echo ""

    check_root
    check_ubuntu
    install_dependencies
    install_docker
    setup_directories
    setup_firewall
    create_docker_compose
    create_coturn_config
    create_env_file
    create_management_scripts
    create_credentials_file
    setup_cron

    # Ask about certificates
    echo ""
    read -p "Do you want to obtain SSL certificates now? (requires DNS to be configured) [y/N]: " get_certs
    if [[ "$get_certs" =~ ^[Yy]$ ]]; then
        install_certbot
        obtain_certificates
    else
        log_warn "Skipping certificate generation. Run manually later:"
        log_warn "certbot certonly --standalone -d smp.${DOMAIN} -d xftp.${DOMAIN} -d turn.${DOMAIN}"
    fi

    # Ask about starting services
    echo ""
    read -p "Do you want to start the services now? [Y/n]: " start_now
    if [[ ! "$start_now" =~ ^[Nn]$ ]]; then
        start_services
    fi

    print_summary
}

# Run main function
main "$@"
