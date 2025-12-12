#!/bin/bash

# ==============================================================================
# PostgreSQL HA Cluster v3.6 - TDE Encryption Enabler
# ==============================================================================
# Enable Transparent Data Encryption (TDE) using LUKS
# Compatible with: Physical/VM/Multipass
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
  PostgreSQL HA Cluster v3.6 - TDE Encryption Enabler
  LUKS Full Disk Encryption with AES-256-XTS
======================================================================
EOF

echo ""
warn "WARNING: This will encrypt PostgreSQL data directory"
warn "Ensure you have backups before proceeding!"
echo ""

# ==============================================================================
# Detect Environment
# ==============================================================================
info "Detecting environment..."

IS_MULTIPASS=false
if grep -q "multipass" /etc/hostname 2>/dev/null || \
   grep -q "multipass" /proc/sys/kernel/hostname 2>/dev/null; then
    IS_MULTIPASS=true
    log "Multipass environment detected"
fi

# ==============================================================================
# Check Prerequisites
# ==============================================================================
info "Checking prerequisites..."

# Check if PostgreSQL installed
if ! systemctl list-unit-files | grep -q patroni; then
    error "Patroni not installed. Install PostgreSQL HA first!"
fi

# Check if cryptsetup installed
if ! command -v cryptsetup &> /dev/null; then
    info "Installing cryptsetup..."
    sudo apt-get update -qq
    sudo apt-get install -y cryptsetup -qq
fi

log "Prerequisites OK"

# ==============================================================================
# Select Device
# ==============================================================================
echo ""
info "Selecting device for TDE..."

if [ "$IS_MULTIPASS" = true ]; then
    # Multipass: Check for loop device or create
    if [ -f /tde-disk.img ]; then
        if losetup -a | grep -q "/tde-disk.img"; then
            TDE_DEVICE=$(losetup -a | grep "/tde-disk.img" | cut -d: -f1)
            log "Loop device found: $TDE_DEVICE"
        else
            info "Setting up loop device..."
            losetup -fP /tde-disk.img
            TDE_DEVICE=$(losetup -a | grep "/tde-disk.img" | cut -d: -f1)
            log "Loop device created: $TDE_DEVICE"
        fi
    else
        warn "TDE disk image not found!"
        read -p "Create 50GB loop device? (yes/no): " CREATE_LOOP
        if [ "$CREATE_LOOP" = "yes" ]; then
            info "Creating 50GB disk image..."
            fallocate -l 50G /tde-disk.img
            losetup -fP /tde-disk.img
            TDE_DEVICE=$(losetup -a | grep "/tde-disk.img" | cut -d: -f1)
            log "Loop device created: $TDE_DEVICE"
        else
            error "TDE disk required. Exiting."
        fi
    fi
else
    # Physical/VM: Show available devices
    echo "Available block devices:"
    lsblk -e7,11 -o NAME,SIZE,TYPE,MOUNTPOINT
    echo ""
    read -p "Enter device for TDE (e.g., /dev/sdb): " TDE_DEVICE
    
    if [ ! -b "$TDE_DEVICE" ]; then
        error "Device $TDE_DEVICE not found"
    fi
fi

echo ""
info "TDE Device: $TDE_DEVICE"
info "Size: $(lsblk -b $TDE_DEVICE 2>/dev/null | tail -1 | awk '{print $4}' | numfmt --to=iec 2>/dev/null || echo 'Unknown')"
echo ""

read -p "Continue with TDE setup on $TDE_DEVICE? (yes/no): " CONFIRM
[ "$CONFIRM" != "yes" ] && exit 0

# ==============================================================================
# Stop PostgreSQL
# ==============================================================================
log "Stopping PostgreSQL services..."

systemctl stop patroni 2>/dev/null || true
sleep 3

# ==============================================================================
# Setup LUKS Encryption
# ==============================================================================
log "Setting up LUKS encryption..."

# Create key directory
mkdir -p /opt/pg-ha-cluster/tde
chmod 700 /opt/pg-ha-cluster/tde

# Generate random key
info "Generating encryption key..."
dd if=/dev/urandom of=/opt/pg-ha-cluster/tde/luks-master.key bs=512 count=1 2>/dev/null
chmod 600 /opt/pg-ha-cluster/tde/luks-master.key

# Format with LUKS
info "Formatting device with LUKS..."
cryptsetup luksFormat \
    --type luks2 \
    --cipher aes-xts-plain64 \
    --key-size 256 \
    --hash sha256 \
    --key-file /opt/pg-ha-cluster/tde/luks-master.key \
    --batch-mode \
    $TDE_DEVICE

log "LUKS formatting complete"

# Open LUKS device
info "Opening encrypted device..."
cryptsetup luksOpen \
    --key-file /opt/pg-ha-cluster/tde/luks-master.key \
    $TDE_DEVICE \
    pg_encrypted_data

log "Encrypted device opened"

# Create filesystem
info "Creating filesystem..."
mkfs.ext4 -L pg_tde_data /dev/mapper/pg_encrypted_data

log "Filesystem created"

# ==============================================================================
# Backup Existing Data
# ==============================================================================
log "Backing up existing PostgreSQL data..."

PG_DATA_DIR="/var/lib/postgresql/16/main"
BACKUP_DIR="/tmp/pg_data_backup_$(date +%Y%m%d_%H%M%S)"

if [ -d "$PG_DATA_DIR" ] && [ "$(ls -A $PG_DATA_DIR 2>/dev/null)" ]; then
    mkdir -p "$BACKUP_DIR"
    cp -a "$PG_DATA_DIR"/* "$BACKUP_DIR/" 2>/dev/null || true
    log "Data backed up to: $BACKUP_DIR"
else
    info "No existing data to backup"
    BACKUP_DIR=""
fi

# ==============================================================================
# Mount Encrypted Volume
# ==============================================================================
log "Mounting encrypted volume..."

# Remove old data
rm -rf "$PG_DATA_DIR"
mkdir -p "$PG_DATA_DIR"

# Mount
mount /dev/mapper/pg_encrypted_data "$PG_DATA_DIR"
chown -R postgres:postgres "$PG_DATA_DIR"
chmod 700 "$PG_DATA_DIR"

log "Encrypted volume mounted"

# Restore data if backup exists
if [ -n "$BACKUP_DIR" ] && [ -d "$BACKUP_DIR" ]; then
    info "Restoring data..."
    cp -a "$BACKUP_DIR"/* "$PG_DATA_DIR/" 2>/dev/null || true
    chown -R postgres:postgres "$PG_DATA_DIR"
    log "Data restored"
fi

# ==============================================================================
# Configure Auto-Mount
# ==============================================================================
log "Configuring auto-mount on boot..."

# Add to crypttab
if ! grep -q "pg_encrypted_data" /etc/crypttab 2>/dev/null; then
    echo "pg_encrypted_data $TDE_DEVICE /opt/pg-ha-cluster/tde/luks-master.key luks" >> /etc/crypttab
fi

# Add to fstab
if ! grep -q "/dev/mapper/pg_encrypted_data" /etc/fstab 2>/dev/null; then
    echo "/dev/mapper/pg_encrypted_data $PG_DATA_DIR ext4 defaults 0 2" >> /etc/fstab
fi

log "Auto-mount configured"

# ==============================================================================
# Create TDE Info File
# ==============================================================================
cat > /opt/pg-ha-cluster/tde/tde-info.txt << EOF
======================================================================
PostgreSQL TDE Configuration
======================================================================

Encryption Type:  LUKS2
Cipher:           AES-XTS-PLAIN64
Key Size:         256-bit
Hash:             SHA-256

Device:           $TDE_DEVICE
Mapped Device:    /dev/mapper/pg_encrypted_data
Mount Point:      $PG_DATA_DIR

Key Location:     /opt/pg-ha-cluster/tde/luks-master.key

Created:          $(date)
Node:             $(hostname)

======================================================================
CRITICAL: Backup this key file to secure offline storage!
WITHOUT this key, data CANNOT be recovered!
======================================================================
EOF

chmod 600 /opt/pg-ha-cluster/tde/tde-info.txt

# ==============================================================================
# Start PostgreSQL
# ==============================================================================
log "Starting PostgreSQL..."

systemctl start patroni
sleep 5

# ==============================================================================
# Verification
# ==============================================================================
echo ""
log "Verifying TDE setup..."

# Check LUKS
if cryptsetup status pg_encrypted_data &>/dev/null; then
    log "LUKS encryption: Active"
else
    error "LUKS encryption: Failed"
fi

# Check mount
if mount | grep -q "$PG_DATA_DIR"; then
    log "Encrypted volume: Mounted"
else
    error "Encrypted volume: Not mounted"
fi

# Check PostgreSQL
if systemctl is-active --quiet patroni; then
    log "PostgreSQL: Running"
else
    warn "PostgreSQL: Not running (check logs)"
fi

# ==============================================================================
# Display Info
# ==============================================================================
echo ""
echo "======================================================================"
echo "TDE Encryption Complete!"
echo "======================================================================"
echo ""
echo "Device:      $TDE_DEVICE"
echo "Encrypted:   /dev/mapper/pg_encrypted_data"
echo "Mount:       $PG_DATA_DIR"
echo "Key:         /opt/pg-ha-cluster/tde/luks-master.key"
echo ""
echo "======================================================================"
echo "CRITICAL - Backup TDE Key NOW!"
echo "======================================================================"
echo ""
echo "Run this command:"
echo "  sudo tar czf ~/tde-keys-\$(hostname)-\$(date +%Y%m%d).tar.gz /opt/pg-ha-cluster/tde/"
echo ""
echo "Copy to SECURE OFFLINE STORAGE!"
echo "WITHOUT this key, data CANNOT be recovered!"
echo ""
echo "======================================================================"
echo ""

# Show encryption status
echo "Encryption Status:"
cryptsetup status pg_encrypted_data
echo ""

log "TDE setup completed successfully!"
