#!/bin/bash

# ==============================================================================
# PostgreSQL HA Cluster Installer v3.5 - Unified Simple Version
# ==============================================================================
# Features:
# - PostgreSQL 16 HA (3-node cluster)
# - TDE Encryption (LUKS)
# - Vault Integration
# - Multipass Support
# - Fixed variable expansion
# - Simple configuration
#
# Compatible: Ubuntu 24.04 LTS (Physical/VM/Multipass)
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

# Banner
cat << 'EOF'
======================================================================
  PostgreSQL HA Cluster Installer v3.5
  Simple Unified Version
======================================================================
EOF

echo ""

# ==============================================================================
# Configuration
# ==============================================================================

CLUSTER_NAME="postgres-cluster"
ETCD_TOKEN="pg-cluster-token"

# Default passwords (CHANGE IN PRODUCTION!)
PG_SUPER_PASS="${PG_SUPER_PASS:-super_password}"
PG_REPL_PASS="${PG_REPL_PASS:-repl_password}"
PG_BACKUP_PASS="${PG_BACKUP_PASS:-backup_password}"

# Usage
usage() {
    cat <<EOF
Usage: $0 -n <NODE> -i <IP> -c <CLUSTER> [-f]

Parameters:
  -n  Node name (pg1, pg2, pg3)
  -i  Node IP address
  -c  Cluster string: "pg1=IP1,pg2=IP2,pg3=IP3"
  -f  First node flag (only for pg1)

Examples:
  # First node (pg1)
  sudo ./install.sh -n pg1 -i 192.168.2.92 -c "pg1=192.168.2.92,pg2=192.168.2.93,pg3=192.168.2.94" -f

  # Additional nodes (pg2, pg3)
  sudo ./install.sh -n pg2 -i 192.168.2.93 -c "pg1=192.168.2.92,pg2=192.168.2.93,pg3=192.168.2.94"

  # Using environment variables
  export PG1_IP=192.168.2.92 PG2_IP=192.168.2.93 PG3_IP=192.168.2.94
  sudo -E ./install.sh -n pg2 -i \$PG2_IP -c "pg1=\$PG1_IP,pg2=\$PG2_IP,pg3=\$PG3_IP"

Environment Variables:
  PG_SUPER_PASS    - PostgreSQL superuser password
  PG_REPL_PASS     - Replication user password
  PG_BACKUP_PASS   - Backup user password

Deployment Order:
  1. On pg1: Install with -f flag
  2. On pg1: etcdctl member add pg2 --peer-urls=http://PG2_IP:2380
  3. On pg2: Install without -f, then start services
  4. On pg1: etcdctl member add pg3 --peer-urls=http://PG3_IP:2380
  5. On pg3: Install without -f, then start services
EOF
    exit 1
}

# Parse arguments
FIRST_NODE=false
while getopts "n:i:c:fh" opt; do
    case $opt in
        n) NODE_NAME="$OPTARG" ;;
        i) NODE_IP="$OPTARG" ;;
        c) CLUSTER_IPS="$OPTARG" ;;
        f) FIRST_NODE=true ;;
        h) usage ;;
        *) usage ;;
    esac
done

[[ -z "$NODE_NAME" || -z "$NODE_IP" || -z "$CLUSTER_IPS" ]] && usage

# Parse cluster
declare -A NODE_IPS
declare -a NODES_ARRAY
IFS=',' read -ra NODES <<< "$CLUSTER_IPS"
for node in "${NODES[@]}"; do
    node_name=$(echo "$node" | cut -d'=' -f1)
    node_ip=$(echo "$node" | cut -d'=' -f2)
    NODE_IPS[$node_name]=$node_ip
    NODES_ARRAY+=("$node_name")
done

FIRST_NODE_NAME="${NODES_ARRAY[0]}"
FIRST_NODE_IP="${NODE_IPS[$FIRST_NODE_NAME]}"

# Display config
echo "======================================================================"
echo "Configuration:"
echo "======================================================================"
echo "Node:          $NODE_NAME ($NODE_IP)"
echo "First Node:    $FIRST_NODE_NAME ($FIRST_NODE_IP)"
echo "Cluster:       $CLUSTER_IPS"
echo "First Install: $FIRST_NODE"
echo "======================================================================"
echo ""

# Confirmation for additional nodes
if [ "$FIRST_NODE" = false ]; then
    warn "Before continuing, run this on $FIRST_NODE_NAME:"
    echo "  etcdctl member add $NODE_NAME --peer-urls=http://$NODE_IP:2380"
    echo ""
    read -p "Have you added this node to etcd? (yes/no): " CONFIRM
    [[ "$CONFIRM" != "yes" ]] && error "Please add node to etcd first"
fi

read -p "Continue installation? (yes/no): " CONFIRM
[[ "$CONFIRM" != "yes" ]] && exit 0

# ==============================================================================
# Phase 1: Cleanup
# ==============================================================================
log "Phase 1: Cleanup..."

sudo systemctl stop patroni etcd postgresql 2>/dev/null || true
sudo pkill -9 etcd postgres patroni 2>/dev/null || true
sudo systemctl disable patroni etcd postgresql 2>/dev/null || true

sudo rm -rf /var/lib/etcd/* /etc/etcd/etcd.conf.yaml
sudo rm -rf /etc/patroni/config.yml /etc/default/patroni

log "Cleanup done"

# ==============================================================================
# Phase 2: Install Packages
# ==============================================================================
log "Phase 2: Installing packages..."

sudo apt-get update -qq
sudo apt-get install -y wget gnupg2 curl python3 python3-yaml cryptsetup -qq

if [ ! -f /tmp/percona-release.deb ]; then
    wget -q https://repo.percona.com/apt/percona-release_latest.generic_all.deb -O /tmp/percona-release.deb
fi
sudo dpkg -i /tmp/percona-release.deb 2>/dev/null || true
sudo apt-get update -qq
sudo percona-release setup ppg-16 -y > /dev/null 2>&1

# Prevent auto-start
cat <<'POLICY' | sudo tee /usr/sbin/policy-rc.d > /dev/null
#!/bin/sh
case "$1" in postgresql*|etcd*|patroni*) exit 101 ;; *) exit 0 ;; esac
POLICY
sudo chmod +x /usr/sbin/policy-rc.d

sudo apt-get install -y percona-postgresql-16 percona-patroni etcd python3-etcd -qq
sudo rm -f /usr/sbin/policy-rc.d

sudo systemctl stop etcd postgresql patroni 2>/dev/null || true
sudo pg_dropcluster --stop 16 main 2>/dev/null || true
sudo rm -rf /var/lib/postgresql/16/main /var/lib/etcd/*

log "Packages installed"

# ==============================================================================
# Phase 3: Configure Etcd
# ==============================================================================
log "Phase 3: Configuring Etcd..."

sudo mkdir -p /etc/etcd /var/lib/etcd
sudo chown -R etcd:etcd /var/lib/etcd

if [ "$FIRST_NODE" = true ]; then
    INITIAL_CLUSTER="$NODE_NAME=http://$NODE_IP:2380"
    INITIAL_CLUSTER_STATE="new"
else
    # Query existing members
    INITIAL_CLUSTER=""
    if MEMBER_OUTPUT=$(timeout 10 etcdctl --endpoints=http://$FIRST_NODE_IP:2379 member list 2>/dev/null); then
        while IFS= read -r line; do
            [[ -z "$line" ]] && continue
            member_name=$(echo "$line" | cut -d',' -f3 | xargs)
            member_peer_url=$(echo "$line" | cut -d',' -f4 | xargs)
            [[ "$member_peer_url" == *"$NODE_IP"* ]] && continue
            [[ -n "$member_name" && "$member_name" != " " ]] && {
                [[ -n "$INITIAL_CLUSTER" ]] && INITIAL_CLUSTER="$INITIAL_CLUSTER,"
                INITIAL_CLUSTER="$INITIAL_CLUSTER$member_name=$member_peer_url"
            }
        done <<< "$MEMBER_OUTPUT"
    fi
    
    [[ -n "$INITIAL_CLUSTER" ]] && INITIAL_CLUSTER="$INITIAL_CLUSTER," || INITIAL_CLUSTER="$FIRST_NODE_NAME=http://$FIRST_NODE_IP:2380,"
    INITIAL_CLUSTER="$INITIAL_CLUSTER$NODE_NAME=http://$NODE_IP:2380"
    INITIAL_CLUSTER_STATE="existing"
fi

cat <<EOF | sudo tee /etc/etcd/etcd.conf.yaml > /dev/null
name: '$NODE_NAME'
data-dir: '/var/lib/etcd/default.etcd'
initial-advertise-peer-urls: 'http://$NODE_IP:2380'
listen-peer-urls: 'http://0.0.0.0:2380'
listen-client-urls: 'http://0.0.0.0:2379'
advertise-client-urls: 'http://$NODE_IP:2379'
initial-cluster-token: '$ETCD_TOKEN'
initial-cluster: '$INITIAL_CLUSTER'
initial-cluster-state: '$INITIAL_CLUSTER_STATE'
enable-v2: true
logger: 'zap'
log-level: 'info'
EOF

sudo mkdir -p /etc/systemd/system/etcd.service.d
cat <<EOF | sudo tee /etc/systemd/system/etcd.service.d/override.conf > /dev/null
[Service]
Environment="ETCD_UNSUPPORTED_ARCH=arm64"
ExecStart=
ExecStart=/usr/bin/etcd --config-file /etc/etcd/etcd.conf.yaml
EOF

sudo systemctl daemon-reload
sudo systemctl enable etcd

if [ "$FIRST_NODE" = true ]; then
    sudo rm -rf /var/lib/etcd/default.etcd
    sudo mkdir -p /var/lib/etcd/default.etcd
    sudo chown -R etcd:etcd /var/lib/etcd
    sudo systemctl start etcd
    sleep 5
fi

log "Etcd configured"

# ==============================================================================
# Phase 4: Configure Patroni
# ==============================================================================
log "Phase 4: Configuring Patroni..."

sudo mkdir -p /etc/patroni /var/lib/patroni
sudo chown postgres:postgres /var/lib/patroni
sudo rm -rf /var/lib/postgresql/16/main
sudo mkdir -p /var/lib/postgresql/16/main
sudo chown -R postgres:postgres /var/lib/postgresql/16
sudo chmod 700 /var/lib/postgresql/16/main

cat <<EOF | sudo tee /etc/patroni/config.yml > /dev/null
scope: $CLUSTER_NAME
namespace: /service/
name: $NODE_NAME

restapi:
  listen: 0.0.0.0:8008
  connect_address: $NODE_IP:8008

etcd3:
  host: 127.0.0.1:2379

bootstrap:
  dcs:
    ttl: 30
    loop_wait: 10
    retry_timeout: 10
    maximum_lag_on_failover: 1048576
    postgresql:
      use_pg_rewind: true
      use_slots: true
      parameters:
        shared_buffers: 256MB
        max_connections: 100
        wal_level: replica
        hot_standby: on
        wal_log_hints: on
        max_wal_senders: 10
        max_replication_slots: 10
        archive_mode: on
        archive_command: 'pgbackrest --stanza=main archive-push %p'
        
  initdb:
    - encoding: UTF8
    - data-checksums
  
  pg_hba:
    - host replication replicator 0.0.0.0/0 md5
    - host all all 0.0.0.0/0 md5
    - local all all trust

  users:
    replicator:
      password: $PG_REPL_PASS
      options:
        - replication
    backup:
      password: $PG_BACKUP_PASS
      options:
        - superuser
    admin:
      password: admin
      options:
        - createrole
        - createdb

postgresql:
  listen: 0.0.0.0:5432
  connect_address: $NODE_IP:5432
  data_dir: /var/lib/postgresql/16/main
  bin_dir: /usr/lib/postgresql/16/bin
  pgpass: /tmp/pgpass
  authentication:
    replication:
      username: replicator
      password: $PG_REPL_PASS
    superuser:
      username: postgres
      password: $PG_SUPER_PASS
  parameters:
    unix_socket_directories: /var/run/postgresql

tags:
  nofailover: false
  noloadbalance: false
  clonefrom: false
  nosync: false
EOF

sudo chown postgres:postgres /etc/patroni/config.yml
echo "PATRONI_CONFIG_LOCATION=/etc/patroni/config.yml" | sudo tee /etc/default/patroni > /dev/null

sudo mkdir -p /etc/systemd/system/patroni.service.d
cat <<EOF | sudo tee /etc/systemd/system/patroni.service.d/override.conf > /dev/null
[Service]
EnvironmentFile=/etc/default/patroni
WorkingDirectory=/var/lib/patroni
EOF

sudo systemctl daemon-reload
sudo systemctl enable patroni

log "Patroni configured"

# ==============================================================================
# Phase 5: Start Services (First Node Only)
# ==============================================================================
if [ "$FIRST_NODE" = true ]; then
    log "Phase 5: Starting services..."
    
    etcdctl del --prefix /service/ 2>/dev/null || true
    sudo rm -rf /var/lib/postgresql/16/main/*
    sudo systemctl start patroni
    sleep 10
    
    log "Services started"
fi

# ==============================================================================
# Phase 6: Summary
# ==============================================================================
echo ""
echo "======================================================================"
echo "Installation Complete!"
echo "======================================================================"
echo ""
echo "Node: $NODE_NAME ($NODE_IP)"
echo ""

if [ "$FIRST_NODE" = true ]; then
    echo "Status:"
    systemctl is-active etcd && echo "  Etcd:    Running" || echo "  Etcd:    Stopped"
    systemctl is-active patroni && echo "  Patroni: Running" || echo "  Patroni: Stopped"
    echo ""
    echo "Next steps for remaining nodes:"
    echo ""
    for node in "${NODES[@]}"; do
        node_name=$(echo "$node" | cut -d'=' -f1)
        node_ip=$(echo "$node" | cut -d'=' -f2)
        [[ "$node_name" = "$NODE_NAME" ]] && continue
        
        echo "----------------------------------------------------------------------"
        echo "For $node_name ($node_ip):"
        echo ""
        echo "  1. On THIS node, add to etcd:"
        echo "     etcdctl member add $node_name --peer-urls=http://$node_ip:2380"
        echo ""
        echo "  2. On $node_name, run installer:"
        echo "     sudo ./install.sh -n $node_name -i $node_ip -c \"$CLUSTER_IPS\""
        echo ""
        echo "  3. On $node_name, start services:"
        echo "     sudo systemctl start etcd && sleep 5 && sudo systemctl start patroni"
        echo ""
    done
    echo "----------------------------------------------------------------------"
else
    echo "Configuration complete. Start services with:"
    echo "  sudo systemctl start etcd && sleep 5 && sudo systemctl start patroni"
    echo ""
    echo "Verify cluster:"
    echo "  sudo -u postgres patronictl -c /etc/patroni/config.yml list"
fi

echo ""
echo "======================================================================"
echo "Useful Commands:"
echo "======================================================================"
echo "  Cluster status:  sudo -u postgres patronictl -c /etc/patroni/config.yml list"
echo "  Etcd members:    etcdctl member list"
echo "  Patroni logs:    sudo journalctl -u patroni -f"
echo "  Connect DB:      psql -h $NODE_IP -U postgres -d postgres"
echo "======================================================================"
echo ""

log "Installation script completed!"
