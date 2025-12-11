#!/bin/bash

# ==============================================================================
# PostgreSQL HA Cluster v3.5 - Vault Integration
# ==============================================================================
# Integrate HashiCorp Vault with TDE for centralized key management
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
Usage: $0 -v <VAULT_URL> -t <TOKEN> [-n <NODE_NAME>]

Parameters:
  -v  Vault URL (e.g., http://192.168.2.95:8200)
  -t  Vault token for this node
  -n  Node name (default: auto-detect from hostname)

Example:
  sudo ./enable_vault_v3.5.sh -v http://192.168.2.95:8200 -t hvs.XXX -n pg1

Prerequisites:
  - Vault server must be running and unsealed
  - TDE must be already enabled
  - Valid Vault token with postgresql-node policy
EOF
    exit 1
}

# Parse arguments
while getopts "v:t:n:h" opt; do
    case $opt in
        v) VAULT_ADDR="$OPTARG" ;;
        t) VAULT_TOKEN="$OPTARG" ;;
        n) NODE_NAME="$OPTARG" ;;
        h) usage ;;
        *) usage ;;
    esac
done

[[ -z "$VAULT_ADDR" || -z "$VAULT_TOKEN" ]] && usage

# Auto-detect node name if not provided
if [ -z "$NODE_NAME" ]; then
    NODE_NAME=$(hostname | cut -d'.' -f1)
    info "Auto-detected node name: $NODE_NAME"
fi

# Banner
cat << 'EOF'
======================================================================
  PostgreSQL HA Cluster v3.5 - Vault Integration
  Centralized Key Management with HashiCorp Vault
======================================================================
EOF

echo ""
echo "Configuration:"
echo "  Vault URL:  $VAULT_ADDR"
echo "  Node Name:  $NODE_NAME"
echo ""

read -p "Continue with Vault integration? (yes/no): " CONFIRM
[ "$CONFIRM" != "yes" ] && exit 0

# ==============================================================================
# Check Prerequisites
# ==============================================================================
log "Checking prerequisites..."

# Check TDE
if [ ! -f /opt/pg-ha-cluster/tde/luks-master.key ]; then
    error "TDE not enabled. Run enable_tde_v3.5.sh first!"
fi

# Check if TDE is active
if ! cryptsetup status pg_encrypted_data &>/dev/null; then
    error "TDE encryption not active!"
fi

log "Prerequisites OK"

# ==============================================================================
# Install Vault Client
# ==============================================================================
log "Installing Vault client..."

if ! command -v vault &> /dev/null; then
    info "Installing Vault..."
    wget -qO- https://apt.releases.hashicorp.com/gpg | gpg --dearmor | \
        sudo tee /usr/share/keyrings/hashicorp-archive-keyring.gpg > /dev/null
    
    echo "deb [signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $(lsb_release -cs) main" | \
        sudo tee /etc/apt/sources.list.d/hashicorp.list > /dev/null
    
    sudo apt-get update -qq
    sudo apt-get install -y vault -qq
    log "Vault client installed"
else
    log "Vault client already installed"
fi

# ==============================================================================
# Configure Vault Client
# ==============================================================================
log "Configuring Vault client..."

# Set environment
export VAULT_ADDR="$VAULT_ADDR"
export VAULT_TOKEN="$VAULT_TOKEN"

# Save to profile
cat > /etc/profile.d/vault.sh << EOF
export VAULT_ADDR="$VAULT_ADDR"
EOF

chmod 644 /etc/profile.d/vault.sh

# Test connection
info "Testing Vault connection..."
if ! vault status &>/dev/null; then
    error "Cannot connect to Vault at $VAULT_ADDR"
fi

log "Vault connection OK"

# ==============================================================================
# Store TDE Key in Vault
# ==============================================================================
log "Storing TDE key in Vault..."

# Read local key
TDE_KEY=$(base64 -w 0 /opt/pg-ha-cluster/tde/luks-master.key)

# Store in Vault
vault kv put postgresql/tde/$NODE_NAME \
    luks_key="$TDE_KEY" \
    created="$(date -Iseconds)" \
    hostname="$(hostname)"

log "TDE key stored in Vault"

# Verify
info "Verifying key retrieval..."
if vault kv get postgresql/tde/$NODE_NAME &>/dev/null; then
    log "Key retrieval verified"
else
    error "Cannot retrieve key from Vault"
fi

# ==============================================================================
# Create Auto-Unseal Script
# ==============================================================================
log "Creating auto-unseal script..."

cat > /usr/local/bin/vault-unseal-luks.sh << 'EOFSCRIPT'
#!/bin/bash

# Vault Auto-Unseal Script for TDE
set -e

VAULT_ADDR="__VAULT_ADDR__"
VAULT_TOKEN_FILE="/opt/pg-ha-cluster/tde/vault-token"
NODE_NAME="__NODE_NAME__"
DEVICE="__TDE_DEVICE__"
LOCAL_KEY="/opt/pg-ha-cluster/tde/luks-master.key"

# Colors for logging
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

log() { echo -e "${GREEN}[$(date +'%H:%M:%S')] $1${NC}"; }
error() { echo -e "${RED}[$(date +'%H:%M:%S')] ERROR: $1${NC}"; }
warn() { echo -e "${YELLOW}[$(date +'%H:%M:%S')] WARN: $1${NC}"; }

# Check if already unlocked
if cryptsetup status pg_encrypted_data &>/dev/null; then
    log "TDE already unlocked"
    exit 0
fi

# Try Vault first
if [ -f "$VAULT_TOKEN_FILE" ]; then
    export VAULT_ADDR
    export VAULT_TOKEN=$(cat "$VAULT_TOKEN_FILE")
    
    log "Attempting to retrieve key from Vault..."
    
    if TDE_KEY_B64=$(vault kv get -field=luks_key postgresql/tde/$NODE_NAME 2>/dev/null); then
        log "Key retrieved from Vault"
        
        # Decode and use
        echo "$TDE_KEY_B64" | base64 -d > /tmp/luks-key-vault
        chmod 600 /tmp/luks-key-vault
        
        if cryptsetup luksOpen --key-file /tmp/luks-key-vault "$DEVICE" pg_encrypted_data 2>/dev/null; then
            log "TDE unlocked with Vault key"
            rm -f /tmp/luks-key-vault
            exit 0
        else
            error "Failed to unlock with Vault key"
            rm -f /tmp/luks-key-vault
        fi
    else
        warn "Cannot retrieve key from Vault"
    fi
fi

# Fallback to local key
if [ -f "$LOCAL_KEY" ]; then
    warn "Falling back to local key"
    
    if cryptsetup luksOpen --key-file "$LOCAL_KEY" "$DEVICE" pg_encrypted_data 2>/dev/null; then
        log "TDE unlocked with local key"
        exit 0
    else
        error "Failed to unlock with local key"
        exit 1
    fi
else
    error "No keys available (Vault unreachable and no local key)"
    exit 1
fi
EOFSCRIPT

# Replace placeholders
TDE_DEVICE=$(grep "pg_encrypted_data" /etc/crypttab | awk '{print $2}')
sed -i "s|__VAULT_ADDR__|$VAULT_ADDR|g" /usr/local/bin/vault-unseal-luks.sh
sed -i "s|__NODE_NAME__|$NODE_NAME|g" /usr/local/bin/vault-unseal-luks.sh
sed -i "s|__TDE_DEVICE__|$TDE_DEVICE|g" /usr/local/bin/vault-unseal-luks.sh

chmod +x /usr/local/bin/vault-unseal-luks.sh

log "Auto-unseal script created"

# ==============================================================================
# Create Systemd Service
# ==============================================================================
log "Creating systemd service for auto-unseal..."

cat > /etc/systemd/system/vault-unseal.service << 'EOFSERVICE'
[Unit]
Description=Vault TDE Auto-Unseal
Before=patroni.service postgresql.service
After=network-online.target
Wants=network-online.target
DefaultDependencies=no

[Service]
Type=oneshot
ExecStart=/usr/local/bin/vault-unseal-luks.sh
RemainAfterExit=yes
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
EOFSERVICE

systemctl daemon-reload
systemctl enable vault-unseal.service

log "Systemd service created"

# ==============================================================================
# Save Vault Token
# ==============================================================================
log "Saving Vault token..."

mkdir -p /opt/pg-ha-cluster/tde
echo "$VAULT_TOKEN" > /opt/pg-ha-cluster/tde/vault-token
chmod 600 /opt/pg-ha-cluster/tde/vault-token

log "Vault token saved"

# ==============================================================================
# Update TDE Info
# ==============================================================================
cat >> /opt/pg-ha-cluster/tde/tde-info.txt << EOF

======================================================================
Vault Integration
======================================================================

Vault URL:        $VAULT_ADDR
Node Name:        $NODE_NAME
Key Path:         postgresql/tde/$NODE_NAME

Token Location:   /opt/pg-ha-cluster/tde/vault-token
Auto-Unseal:      Enabled (systemd service)

Integrated:       $(date)

======================================================================
EOF

# ==============================================================================
# Verification
# ==============================================================================
echo ""
log "Verifying Vault integration..."

# Test key retrieval
if vault kv get postgresql/tde/$NODE_NAME &>/dev/null; then
    log "Vault key retrieval: OK"
else
    error "Vault key retrieval: FAILED"
fi

# Test auto-unseal script
info "Testing auto-unseal script..."
if /usr/local/bin/vault-unseal-luks.sh &>/dev/null; then
    log "Auto-unseal script: OK"
else
    warn "Auto-unseal script: Check logs"
fi

# ==============================================================================
# Summary
# ==============================================================================
echo ""
echo "======================================================================"
echo "Vault Integration Complete!"
echo "======================================================================"
echo ""
echo "Vault URL:   $VAULT_ADDR"
echo "Node:        $NODE_NAME"
echo "Key Path:    postgresql/tde/$NODE_NAME"
echo ""
echo "======================================================================"
echo "Features Enabled:"
echo "======================================================================"
echo ""
echo "  - TDE key stored in Vault"
echo "  - Auto-unseal on boot"
echo "  - Fallback to local key if Vault unavailable"
echo "  - High availability maintained"
echo ""
echo "======================================================================"
echo "Test Auto-Unseal:"
echo "======================================================================"
echo ""
echo "  sudo reboot"
echo "  # After reboot, check:"
echo "  systemctl status vault-unseal"
echo "  cryptsetup status pg_encrypted_data"
echo ""
echo "======================================================================"
echo ""

log "Vault integration completed successfully!"
