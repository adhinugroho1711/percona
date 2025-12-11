#!/bin/bash

# ==============================================================================
# PostgreSQL HA Cluster v3.5 - Simple Configuration
# ==============================================================================
# This file contains all configuration for your cluster
# Edit the values below, then source this file
# ==============================================================================

# ------------------------------------------------------------------------------
# NETWORK CONFIGURATION
# ------------------------------------------------------------------------------

# Vault Server (optional, for key management)
VAULT_IP="192.168.2.95"
VAULT_PORT="8200"

# PostgreSQL Nodes
PG1_IP="192.168.2.92"
PG2_IP="192.168.2.93"
PG3_IP="192.168.2.94"

# Node names
PG1_NAME="pg1"
PG2_NAME="pg2"
PG3_NAME="pg3"

# Cluster string for installer
CLUSTER_STRING="pg1=${PG1_IP},pg2=${PG2_IP},pg3=${PG3_IP}"

# ------------------------------------------------------------------------------
# PASSWORDS - CHANGE THESE IN PRODUCTION!
# ------------------------------------------------------------------------------

PG_SUPER_PASS="super_password_change_me"
PG_REPL_PASS="repl_password_change_me"
PG_BACKUP_PASS="backup_password_change_me"

# ------------------------------------------------------------------------------
# TDE CONFIGURATION (optional)
# ------------------------------------------------------------------------------

# Device for TDE encryption
# Physical: /dev/sdb, /dev/vdb, etc.
# Multipass: /dev/loop0 (auto-created)
TDE_DEVICE="/dev/sdb"

# ------------------------------------------------------------------------------
# PMM MONITORING CONFIGURATION (optional)
# ------------------------------------------------------------------------------

# PMM Server
PMM_SERVER_IP="192.168.2.99"
PMM_SERVER_PORT="443"

# PostgreSQL Monitoring User
PMM_MONITOR_USER="pmm"
PMM_MONITOR_PASS="pmm_password_change_me"

# ------------------------------------------------------------------------------
# EXPORT VARIABLES
# ------------------------------------------------------------------------------

export VAULT_IP VAULT_PORT
export PG1_IP PG2_IP PG3_IP
export PG1_NAME PG2_NAME PG3_NAME
export CLUSTER_STRING
export PG_SUPER_PASS PG_REPL_PASS PG_BACKUP_PASS
export TDE_DEVICE
export PMM_SERVER_IP PMM_SERVER_PORT PMM_MONITOR_USER PMM_MONITOR_PASS

# ------------------------------------------------------------------------------
# HELPER FUNCTIONS
# ------------------------------------------------------------------------------

# Install PostgreSQL node
install_pg_node() {
    local node=$1
    local ip=$2
    
    if [ -z "$node" ] || [ -z "$ip" ]; then
        echo "Usage: install_pg_node <node_name> <node_ip>"
        return 1
    fi
    
    echo "Installing $node at $ip..."
    
    if [ "$node" = "$PG1_NAME" ]; then
        # First node with -f flag
        sudo -E ./install_pg_ha_v3.5_simple.sh \
            -n "$node" \
            -i "$ip" \
            -c "$CLUSTER_STRING" \
            -f
    else
        # Additional nodes
        sudo -E ./install_pg_ha_v3.5_simple.sh \
            -n "$node" \
            -i "$ip" \
            -c "$CLUSTER_STRING"
    fi
}

# Add node to etcd cluster
add_node_to_etcd() {
    local node=$1
    local ip=$2
    
    if [ -z "$node" ] || [ -z "$ip" ]; then
        echo "Usage: add_node_to_etcd <node_name> <node_ip>"
        return 1
    fi
    
    echo "Adding $node to etcd cluster..."
    etcdctl member add "$node" --peer-urls="http://${ip}:2380"
}

# Start services on node
start_services() {
    echo "Starting services..."
    sudo systemctl start etcd && sleep 5 && sudo systemctl start patroni
}

# Check cluster status
check_cluster() {
    echo "Cluster Status:"
    sudo -u postgres patronictl -c /etc/patroni/config.yml list
}

# Setup PMM monitoring (optional)
setup_pmm_monitoring() {
    if [ -z "$PMM_SERVER_IP" ]; then
        echo "ERROR: PMM_SERVER_IP not configured"
        return 1
    fi
    
    echo "Setting up PMM monitoring..."
    echo "PMM Server: $PMM_SERVER_IP"
    
    if [ -f "./setup_pmm_v3.5.sh" ]; then
        sudo -E ./setup_pmm_v3.5.sh -m client \
            -s "$PMM_SERVER_IP" \
            -u "$PMM_MONITOR_USER" \
            -p "$PMM_MONITOR_PASS"
    else
        echo "ERROR: setup_pmm_v3.5.sh not found"
        return 1
    fi
}

# Show installation commands
show_install_commands() {
    cat <<EOF
======================================================================
PostgreSQL HA Cluster v3.5 - Installation Commands
======================================================================

Configuration:
  Vault:  $VAULT_IP
  pg1:    $PG1_IP
  pg2:    $PG2_IP
  pg3:    $PG3_IP

----------------------------------------------------------------------
STEP 1: Install pg1 (First Node)
----------------------------------------------------------------------

On pg1:
  install_pg_node $PG1_NAME $PG1_IP

----------------------------------------------------------------------
STEP 2: Add pg2 to etcd cluster
----------------------------------------------------------------------

On pg1:
  add_node_to_etcd $PG2_NAME $PG2_IP

----------------------------------------------------------------------
STEP 3: Install pg2
----------------------------------------------------------------------

On pg2:
  install_pg_node $PG2_NAME $PG2_IP
  start_services

----------------------------------------------------------------------
STEP 4: Add pg3 to etcd cluster
----------------------------------------------------------------------

On pg1:
  add_node_to_etcd $PG3_NAME $PG3_IP

----------------------------------------------------------------------
STEP 5: Install pg3
----------------------------------------------------------------------

On pg3:
  install_pg_node $PG3_NAME $PG3_IP
  start_services

----------------------------------------------------------------------
STEP 6: Verify cluster
----------------------------------------------------------------------

On any node:
  check_cluster

======================================================================
EOF
}

# Validate configuration
validate_config() {
    local valid=true
    
    echo "Validating configuration..."
    
    # Check IPs are set
    if [[ "$PG1_IP" == "192.168.2.92" ]] || \
       [[ "$PG2_IP" == "192.168.2.93" ]] || \
       [[ "$PG3_IP" == "192.168.2.94" ]]; then
        echo "WARNING: Using default IP addresses"
        echo "Please update PG1_IP, PG2_IP, PG3_IP in config file"
        valid=false
    fi
    
    # Check passwords changed
    if [[ "$PG_SUPER_PASS" == *"change_me"* ]] || \
       [[ "$PG_REPL_PASS" == *"change_me"* ]] || \
       [[ "$PG_BACKUP_PASS" == *"change_me"* ]]; then
        echo "WARNING: Default passwords detected!"
        echo "Please change passwords in config file"
        valid=false
    fi
    
    if [ "$valid" = false ]; then
        echo ""
        echo "Configuration validation FAILED!"
        echo "Please fix the issues above"
        return 1
    fi
    
    echo "Configuration validated OK"
    return 0
}

# Display configuration
show_config() {
    cat <<EOF
======================================================================
Current Configuration
======================================================================

Network:
  Vault:  $VAULT_IP:$VAULT_PORT
  pg1:    $PG1_IP ($PG1_NAME)
  pg2:    $PG2_IP ($PG2_NAME)
  pg3:    $PG3_IP ($PG3_NAME)

Cluster String:
  $CLUSTER_STRING

TDE Device:
  $TDE_DEVICE

Passwords:
  Super:  ${PG_SUPER_PASS:0:5}***
  Repl:   ${PG_REPL_PASS:0:5}***
  Backup: ${PG_BACKUP_PASS:0:5}***

======================================================================
EOF
}

# ------------------------------------------------------------------------------
# AUTO-RUN ON SOURCE
# ------------------------------------------------------------------------------

echo "========================================================================"
echo "PostgreSQL HA Cluster v3.5 - Configuration Loaded"
echo "========================================================================"
echo ""

validate_config

echo ""
show_config

echo ""
echo "Available commands:"
echo "  install_pg_node <node> <ip>  - Install PostgreSQL node"
echo "  add_node_to_etcd <node> <ip> - Add node to etcd"
echo "  start_services                - Start etcd and patroni"
echo "  check_cluster                 - Show cluster status"
echo "  show_install_commands         - Show full installation steps"
echo ""
echo "Quick start:"
echo "  show_install_commands"
echo ""
