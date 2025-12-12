#!/bin/bash

# ==============================================================================
# PostgreSQL HA Cluster v3.6 - PMM Monitoring Setup
# ==============================================================================
# Install and configure Percona Monitoring and Management (PMM)
# Web GUI for monitoring PostgreSQL cluster
# ==============================================================================

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log() { echo -e "${GREEN}[$(date +'%H:%M:%S')] OK $1${NC}"; }
error() { echo -e "${RED}[$(date +'%H:%M:%S')] ERROR: $1${NC}"; exit 1; }
warn() { echo -e "${YELLOW}[$(date +'%H:%M:%S')] WARN: $1${NC}"; }
info() { echo -e "${BLUE}[$(date +'%H:%M:%S')] INFO: $1${NC}"; }

# Usage
usage() {
    cat <<EOF
Usage: $0 -m <MODE> [-s <PMM_SERVER>] [-u <USER>] [-p <PASS>]

Modes:
  server  - Install PMM Server (web GUI)
  client  - Install PMM Client (on PostgreSQL nodes)

Parameters:
  -m  Mode (server or client)
  -s  PMM Server IP (required for client mode)
  -u  PostgreSQL monitoring user (default: pmm)
  -p  PostgreSQL monitoring password (default: pmm_password)

Examples:
  # Install PMM Server
  sudo ./setup_pmm_v3.6.sh -m server

  # Install PMM Client on PostgreSQL node
  sudo ./setup_pmm_v3.6.sh -m client -s 192.168.2.99

  # With custom credentials
  sudo ./setup_pmm_v3.6.sh -m client -s 192.168.2.99 -u monitor -p secret123
EOF
    exit 1
}

# Parse arguments
MODE=""
PMM_SERVER=""
PG_MONITOR_USER="pmm"
PG_MONITOR_PASS="pmm_password"

while getopts "m:s:u:p:h" opt; do
    case $opt in
        m) MODE="$OPTARG" ;;
        s) PMM_SERVER="$OPTARG" ;;
        u) PG_MONITOR_USER="$OPTARG" ;;
        p) PG_MONITOR_PASS="$OPTARG" ;;
        h) usage ;;
        *) usage ;;
    esac
done

[[ -z "$MODE" ]] && usage
[[ "$MODE" != "server" && "$MODE" != "client" ]] && error "Invalid mode. Use 'server' or 'client'"
[[ "$MODE" = "client" && -z "$PMM_SERVER" ]] && error "PMM Server IP required for client mode"

# Banner
cat << 'EOF'
======================================================================
  PostgreSQL HA Cluster v3.6 - PMM Monitoring Setup
  Percona Monitoring and Management
======================================================================
EOF

echo ""

# ==============================================================================
# PMM SERVER INSTALLATION
# ==============================================================================
if [ "$MODE" = "server" ]; then
    log "Installing PMM Server..."
    
    # Check if Docker installed
    if ! command -v docker &> /dev/null; then
        info "Installing Docker..."
        
        # Install Docker
        sudo apt-get update -qq
        sudo apt-get install -y ca-certificates curl gnupg -qq
        
        # Add Docker GPG key
        sudo install -m 0755 -d /etc/apt/keyrings
        curl -fsSL https://download.docker.com/linux/ubuntu/gpg | \
            sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg
        sudo chmod a+r /etc/apt/keyrings/docker.gpg
        
        # Add Docker repository
        echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | \
            sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
        
        sudo apt-get update -qq
        sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin -qq
        
        # Start Docker
        sudo systemctl start docker
        sudo systemctl enable docker
        
        log "Docker installed"
    else
        log "Docker already installed"
    fi
    
    # Check if PMM Server already running
    if docker ps | grep -q pmm-server; then
        warn "PMM Server already running"
        PMM_RUNNING=true
    else
        PMM_RUNNING=false
    fi
    
    if [ "$PMM_RUNNING" = false ]; then
        info "Creating PMM Server data volume..."
        docker volume create pmm-data 2>/dev/null || true
        
        info "Starting PMM Server container..."
        docker run -d \
            --name pmm-server \
            --restart always \
            -p 80:80 \
            -p 443:443 \
            -v pmm-data:/srv \
            percona/pmm-server:2
        
        log "PMM Server started"
        
        # Wait for PMM to be ready
        info "Waiting for PMM Server to be ready (max 60s)..."
        for i in {1..60}; do
            if curl -s http://localhost/ping &>/dev/null; then
                log "PMM Server ready"
                break
            fi
            echo -n "."
            sleep 1
        done
        echo ""
    fi
    
    # Get server IP
    SERVER_IP=$(hostname -I | awk '{print $1}')
    
    # Get admin password
    info "Getting admin password..."
    ADMIN_PASS=$(docker exec pmm-server cat /srv/grafana/data/admin-password 2>/dev/null || echo "admin")
    
    # Display info
    echo ""
    echo "======================================================================"
    echo "PMM Server Installation Complete!"
    echo "======================================================================"
    echo ""
    echo "Web Interface:"
    echo "  URL:      http://$SERVER_IP"
    echo "  Username: admin"
    echo "  Password: $ADMIN_PASS"
    echo ""
    echo "======================================================================"
    echo "Next Steps:"
    echo "======================================================================"
    echo ""
    echo "1. Access web interface at http://$SERVER_IP"
    echo "2. Login with credentials above"
    echo "3. Install PMM Client on PostgreSQL nodes:"
    echo ""
    echo "   sudo ./setup_pmm_v3.6.sh -m client -s $SERVER_IP"
    echo ""
    echo "======================================================================"
    echo ""
    
    # Save info
    cat > /root/pmm-server-info.txt << EOFINFO
PMM Server Information
======================

Installation Date: $(date)
Server IP: $SERVER_IP

Web Interface:
  URL: http://$SERVER_IP
  Username: admin
  Password: $ADMIN_PASS

Docker Container:
  Name: pmm-server
  Status: $(docker ps --filter name=pmm-server --format "{{.Status}}")

Commands:
  Check status:  docker ps -a | grep pmm-server
  View logs:     docker logs pmm-server
  Restart:       docker restart pmm-server
  Stop:          docker stop pmm-server
  Start:         docker start pmm-server

Next: Install PMM Client on PostgreSQL nodes
EOFINFO
    
    log "Info saved to /root/pmm-server-info.txt"

# ==============================================================================
# PMM CLIENT INSTALLATION
# ==============================================================================
elif [ "$MODE" = "client" ]; then
    log "Installing PMM Client..."
    
    # Install PMM Client
    if ! command -v pmm-admin &> /dev/null; then
        info "Installing PMM Client package..."
        
        wget https://repo.percona.com/apt/percona-release_latest.generic_all.deb -O /tmp/percona-release.deb 2>/dev/null
        sudo dpkg -i /tmp/percona-release.deb 2>/dev/null || true
        sudo apt-get update -qq
        sudo apt-get install -y pmm2-client -qq
        
        log "PMM Client installed"
    else
        log "PMM Client already installed"
    fi
    
    # Register with PMM Server
    info "Registering with PMM Server ($PMM_SERVER)..."
    
    # Check if already registered
    if pmm-admin status 2>/dev/null | grep -q "PMM Server"; then
        warn "Already registered with PMM Server"
        pmm-admin status
    else
        pmm-admin config --server-insecure-tls --server-url=https://admin:admin@$PMM_SERVER:443
        log "Registered with PMM Server"
    fi
    
    # Create PostgreSQL monitoring user
    info "Creating PostgreSQL monitoring user..."
    
    # Check if Patroni is running
    if systemctl is-active --quiet patroni; then
        # Get PostgreSQL connection info
        PG_PORT=5432
        PG_HOST=$(hostname -I | awk '{print $1}')
        
        # Wait for PostgreSQL
        sleep 3
        
        # Create monitoring user
        sudo -u postgres psql -c "CREATE USER $PG_MONITOR_USER WITH PASSWORD '$PG_MONITOR_PASS';" 2>/dev/null || \
            warn "User $PG_MONITOR_USER may already exist"
        
        sudo -u postgres psql -c "GRANT pg_monitor TO $PG_MONITOR_USER;" 2>/dev/null || true
        sudo -u postgres psql -c "ALTER USER $PG_MONITOR_USER SET SEARCH_PATH TO \$user,public,pg_catalog;" 2>/dev/null || true
        
        log "Monitoring user created"
        
        # Add PostgreSQL service to PMM
        info "Adding PostgreSQL service to PMM..."
        
        NODE_NAME=$(hostname)
        
        # Check if service already exists
        if pmm-admin list 2>/dev/null | grep -q "postgresql"; then
            warn "PostgreSQL service already registered"
        else
            pmm-admin add postgresql \
                --username=$PG_MONITOR_USER \
                --password=$PG_MONITOR_PASS \
                --host=$PG_HOST \
                --port=$PG_PORT \
                --query-source=pgstatmonitor \
                $NODE_NAME-postgres
            
            log "PostgreSQL service added"
        fi
        
        # Install pg_stat_monitor extension
        info "Installing pg_stat_monitor extension..."
        
        if sudo -u postgres psql -c "CREATE EXTENSION IF NOT EXISTS pg_stat_monitor;" 2>/dev/null; then
            log "pg_stat_monitor installed"
        else
            warn "Could not install pg_stat_monitor (optional)"
        fi
        
    else
        warn "PostgreSQL/Patroni not running. Start it first!"
    fi
    
    # Display status
    echo ""
    echo "======================================================================"
    echo "PMM Client Installation Complete!"
    echo "======================================================================"
    echo ""
    echo "Node: $(hostname)"
    echo "PMM Server: $PMM_SERVER"
    echo ""
    echo "Registered Services:"
    pmm-admin list
    echo ""
    echo "======================================================================"
    echo "Access Monitoring:"
    echo "======================================================================"
    echo ""
    echo "Open browser: http://$PMM_SERVER"
    echo "Login: admin / admin (change on first login)"
    echo ""
    echo "Navigate to: Dashboards -> PostgreSQL"
    echo ""
    echo "======================================================================"
    echo ""
    
    # Save info
    cat > /root/pmm-client-info.txt << EOFINFO
PMM Client Information
======================

Installation Date: $(date)
Node: $(hostname)
PMM Server: $PMM_SERVER

PostgreSQL Monitoring:
  User: $PG_MONITOR_USER
  Database: postgres
  Port: 5432

Services Registered:
$(pmm-admin list)

Commands:
  Check status:   pmm-admin status
  List services:  pmm-admin list
  View summary:   pmm-admin summary

Web Interface: http://$PMM_SERVER
EOFINFO
    
    log "Info saved to /root/pmm-client-info.txt"
fi

# ==============================================================================
# Final Summary
# ==============================================================================
echo ""
log "PMM $MODE setup completed successfully!"

if [ "$MODE" = "server" ]; then
    echo ""
    echo "Access PMM at: http://$(hostname -I | awk '{print $1}')"
    echo "Default credentials: admin / admin"
fi

echo ""
