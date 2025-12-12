#!/bin/bash

# ==============================================================================
# HAPROXY LOAD BALANCER INSTALLER v3.6
# ==============================================================================
# Purpose: Install and configure HAProxy for PostgreSQL HA cluster load balancing
# Features:
#  - Load balancing across all PostgreSQL nodes
#  - Health checks via Patroni API
#  - Read/write splitting capability
#  - Statistics dashboard (port 8404)
#  - Auto-failover detection
# ==============================================================================

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log() { echo -e "${GREEN}[$(date +'%Y-%m-%d %H:%M:%S')] ✓ $1${NC}"; }
error() { echo -e "${RED}[$(date +'%Y-%m-%d %H:%M:%S')] ✗ ERROR: $1${NC}"; exit 1; }
warn() { echo -e "${YELLOW}[$(date +'%Y-%m-%d %H:%M:%S')] ⚠ $1${NC}"; }
info() { echo -e "${BLUE}[$(date +'%Y-%m-%d %H:%M:%S')] ℹ $1${NC}"; }

usage() {
    cat <<EOF
==========================================
HAProxy Load Balancer Installer v3.6
==========================================

Usage: $0 -p <PG_NODES> [-s <STATS_PASS>]

Parameters:
  -p  PostgreSQL nodes (format: pg1=ip1:port1,pg2=ip2:port2,pg3=ip3:port3)
  -s  HAProxy stats password (optional, default: haproxy)

Example:
  sudo ./install_haproxy_v3.6.sh \\
    -p "pg1=192.168.2.92:6432,pg2=192.168.2.93:6432,pg3=192.168.2.94:6432" \\
    -s "mystatspassword"

Features:
  - Port 5000: Load balanced PostgreSQL connections
  - Port 8404: HAProxy statistics dashboard
  - Health checks every 3 seconds
  - Auto-detect leader via Patroni API

Post-installation:
  - Stats: http://<haproxy_ip>:8404/stats
  - Connect: psql -h <haproxy_ip> -p 5000 -U postgres

==========================================
EOF
    exit 1
}

# Parse arguments
STATS_PASS="haproxy"
while getopts "p:s:h" opt; do
    case $opt in
        p) PG_NODES="$OPTARG" ;;
        s) STATS_PASS="$OPTARG" ;;
        h) usage ;;
        *) usage ;;
    esac
done

[[ -z "$PG_NODES" ]] && usage

# Parse nodes
declare -A NODES
IFS=',' read -ra NODE_LIST <<< "$PG_NODES"
for node in "${NODE_LIST[@]}"; do
    node_name=$(echo "$node" | cut -d'=' -f1)
    node_info=$(echo "$node" | cut -d'=' -f2)
    node_ip=$(echo "$node_info" | cut -d':' -f1)
    node_port=$(echo "$node_info" | cut -d':' -f2)
    NODES[$node_name]="$node_ip:$node_port"
done

# Display config
cat <<EOF
==========================================
HAProxy Load Balancer Configuration
==========================================
PostgreSQL Nodes:
EOF

for node in "${!NODES[@]}"; do
    echo "  - $node: ${NODES[$node]}"
done

cat <<EOF
Load Balancer Port: 5000
Stats Port:         8404
Stats Password:     $STATS_PASS
==========================================
EOF

read -p "Continue with installation? (yes/no): " CONFIRM
[[ "$CONFIRM" != "yes" ]] && exit 0

# ==============================================================================
# PHASE 1: INSTALL HAPROXY
# ==============================================================================
log "Phase 1: Installing HAProxy..."

sudo apt-get update -qq
sudo apt-get install -y haproxy -qq

log "HAProxy installed"

# ==============================================================================
# PHASE 2: CONFIGURE HAPROXY
# ==============================================================================
log "Phase 2: Configuring HAProxy..."

# Backup original config
sudo cp /etc/haproxy/haproxy.cfg /etc/haproxy/haproxy.cfg.backup

# Create new config
cat <<EOF | sudo tee /etc/haproxy/haproxy.cfg > /dev/null
# ==============================================================================
# HAProxy Configuration for PostgreSQL HA Cluster v3.6
# ==============================================================================
# Generated: $(date)
# ==============================================================================

global
    log /dev/log    local0
    log /dev/log    local1 notice
    chroot /var/lib/haproxy
    stats socket /run/haproxy/admin.sock mode 660 level admin
    stats timeout 30s
    user haproxy
    group haproxy
    daemon
    maxconn 2000

    # Default SSL material locations
    ca-base /etc/ssl/certs
    crt-base /etc/ssl/private

    # See: https://ssl-config.mozilla.org/#server=haproxy&server-version=2.0.3&config=intermediate
    ssl-default-bind-ciphers ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:ECDHE-ECDSA-CHACHA20-POLY1305:ECDHE-RSA-CHACHA20-POLY1305:DHE-RSA-AES128-GCM-SHA256:DHE-RSA-AES256-GCM-SHA384
    ssl-default-bind-ciphersuites TLS_AES_128_GCM_SHA256:TLS_AES_256_GCM_SHA384:TLS_CHACHA20_POLY1305_SHA256
    ssl-default-bind-options ssl-min-ver TLSv1.2 no-tls-tickets

defaults
    log     global
    mode    tcp
    option  tcplog
    option  dontlognull
    timeout connect 10s
    timeout client  30s
    timeout server  30s
    errorfile 400 /etc/haproxy/errors/400.http
    errorfile 403 /etc/haproxy/errors/403.http
    errorfile 408 /etc/haproxy/errors/408.http
    errorfile 500 /etc/haproxy/errors/500.http
    errorfile 502 /etc/haproxy/errors/502.http
    errorfile 503 /etc/haproxy/errors/503.http
    errorfile 504 /etc/haproxy/errors/504.http

# ==============================================================================
# STATISTICS DASHBOARD
# ==============================================================================
listen stats
    bind *:8404
    mode http
    stats enable
    stats uri /stats
    stats refresh 5s
    stats show-legends
    stats show-node
    stats auth admin:$STATS_PASS
    stats admin if TRUE

# ==============================================================================
# POSTGRESQL FRONTEND - Load Balanced
# ==============================================================================
frontend pgsql_front
    bind *:5000
    mode tcp
    default_backend pgsql_back

# ==============================================================================
# POSTGRESQL BACKEND - All Nodes
# ==============================================================================
backend pgsql_back
    mode tcp
    balance roundrobin
    option tcp-check
    
    # Health check via Patroni API
    # Checks /health endpoint every 3s
    tcp-check connect port 8008
    tcp-check send GET\ /health\ HTTP/1.1\\r\\nHost:\ patroni\\r\\n\\r\\n
    tcp-check expect string \"running\"
    
EOF

# Add servers dynamically
for node in $(echo "${!NODES[@]}" | tr ' ' '\n' | sort); do
    node_info="${NODES[$node]}"
    node_ip=$(echo "$node_info" | cut -d':' -f1)
    node_port=$(echo "$node_info" | cut -d':' -f2)
    
    echo "    server $node $node_info check inter 3s fall 3 rise 2 on-marked-down shutdown-sessions" | \
        sudo tee -a /etc/haproxy/haproxy.cfg > /dev/null
done

# Add write/read backends for advanced usage
cat <<'EOF' | sudo tee -a /etc/haproxy/haproxy.cfg > /dev/null

# ==============================================================================
# POSTGRESQL WRITE BACKEND - Primary Only
# ==============================================================================
# Use this backend for write-only connections if needed
# Connect via port 5001
# ==============================================================================
frontend pgsql_write_front
    bind *:5001
    mode tcp
    default_backend pgsql_write_back

backend pgsql_write_back
    mode tcp
    option tcp-check
    
    # Check for primary role
    tcp-check connect port 8008
    tcp-check send GET\ /primary\ HTTP/1.1\\r\\nHost:\ patroni\\r\\n\\r\\n
    tcp-check expect string \"running\"
    
EOF

# Add write backend servers
for node in $(echo "${!NODES[@]}" | tr ' ' '\n' | sort); do
    node_info="${NODES[$node]}"
    echo "    server $node $node_info check inter 3s fall 3 rise 2" | \
        sudo tee -a /etc/haproxy/haproxy.cfg > /dev/null
done

# Add read backend
cat <<'EOF' | sudo tee -a /etc/haproxy/haproxy.cfg > /dev/null

# ==============================================================================
# POSTGRESQL READ BACKEND - Replicas Only
# ==============================================================================
# Use this backend for read-only connections if needed
# Connect via port 5002
# ==============================================================================
frontend pgsql_read_front
    bind *:5002
    mode tcp
    default_backend pgsql_read_back

backend pgsql_read_back
    mode tcp
    balance roundrobin
    option tcp-check
    
    # Check for replica role
    tcp-check connect port 8008
    tcp-check send GET\ /replica\ HTTP/1.1\\r\\nHost:\ patroni\\r\\n\\r\\n
    tcp-check expect string \"running\"
    
EOF

# Add read backend servers
for node in $(echo "${!NODES[@]}" | tr ' ' '\n' | sort); do
    node_info="${NODES[$node]}"
    echo "    server $node $node_info check inter 3s fall 3 rise 2" | \
        sudo tee -a /etc/haproxy/haproxy.cfg > /dev/null
done

log "HAProxy configuration created"

# ==============================================================================
# PHASE 3: VALIDATE & START
# ==============================================================================
log "Phase 3: Validating configuration..."

# Test config
if sudo haproxy -c -f /etc/haproxy/haproxy.cfg; then
    log "Configuration valid"
else
    error "Configuration validation failed"
fi

# Enable and start HAProxy
sudo systemctl enable haproxy
sudo systemctl restart haproxy

# Wait for startup
sleep 3

if systemctl is-active --quiet haproxy; then
    log "HAProxy is running"
else
    error "HAProxy failed to start. Check: journalctl -u haproxy"
fi

# ==============================================================================
# PHASE 4: DISPLAY INFO
# ==============================================================================
log "Phase 4: Installation complete!"

HAPROXY_IP=$(hostname -I | awk '{print $1}')

echo ""
echo "=========================================="
echo "HAProxy Load Balancer Status:"
echo "=========================================="
sudo systemctl status haproxy --no-pager | head -10
echo ""
echo "=========================================="
echo "Connection Information:"
echo "=========================================="
echo ""
echo "Load Balanced (All nodes):"
echo "  psql -h $HAPROXY_IP -p 5000 -U postgres"
echo ""
echo "Write Only (Primary):"
echo "  psql -h $HAPROXY_IP -p 5001 -U postgres"
echo ""
echo "Read Only (Replicas):"
echo "  psql -h $HAPROXY_IP -p 5002 -U postgres"
echo ""
echo "Statistics Dashboard:"
echo "  URL:      http://$HAPROXY_IP:8404/stats"
echo "  Username: admin"
echo "  Password: $STATS_PASS"
echo ""
echo "=========================================="
echo "Testing Connection:"
echo "=========================================="
echo ""

# Test connection
if psql -h localhost -p 5000 -U postgres -c "SELECT 'HAProxy connection successful!' as status;" 2>/dev/null; then
    log "Connection test successful!"
else
    warn "Could not test connection. Verify PostgreSQL is running."
fi

echo ""
echo "=========================================="
echo "Useful Commands:"
echo "=========================================="
echo "  Check status:    sudo systemctl status haproxy"
echo "  View logs:       sudo journalctl -u haproxy -f"
echo "  Reload config:   sudo systemctl reload haproxy"
echo "  Test config:     sudo haproxy -c -f /etc/haproxy/haproxy.cfg"
echo "=========================================="
echo ""

log "HAProxy installation complete!"
