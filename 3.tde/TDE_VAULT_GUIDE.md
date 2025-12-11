# PostgreSQL HA Cluster v3.5 - TDE & Vault Guide

## PENJELASAN

### TDE (Transparent Data Encryption)
- Enkripsi full disk menggunakan LUKS
- Cipher: AES-256-XTS
- Melindungi data at rest
- Optional (tidak wajib)

### Vault Integration
- Centralized key management
- Auto-unseal saat boot
- Fallback ke local key jika Vault down
- Optional (tidak wajib)

### Flag -f untuk Leader
Flag `-f` MASIH ADA dan WAJIB untuk node pertama (pg1)!

**Di config.sh, lihat helper function:**
```bash
install_pg_node() {
    if [ "$node" = "$PG1_NAME" ]; then
        # First node DENGAN -f flag
        sudo -E ./install_pg_ha_v3.5_simple.sh -n $node -i $ip -c "$cluster" -f
    else
        # Additional nodes TANPA -f flag
        sudo -E ./install_pg_ha_v3.5_simple.sh -n $node -i $ip -c "$cluster"
    fi
}
```

**Cara membedakan:**
- **pg1 (Leader)**: Install dengan `install_pg_node pg1 $PG1_IP` → otomatis ada flag `-f`
- **pg2, pg3 (Replica)**: Install dengan `install_pg_node pg2 $PG2_IP` → otomatis TANPA flag `-f`

---

## INSTALASI TDE (OPTIONAL)

### Prerequisites
1. PostgreSQL HA sudah terinstall
2. Disk tambahan tersedia:
   - Physical/VM: /dev/sdb atau /dev/vdb
   - Multipass: Loop device (auto-create)

### Langkah-langkah

#### 1. Download TDE Script
```bash
# File: enable_tde_v3.5.sh sudah tersedia
chmod +x enable_tde_v3.5.sh
```

#### 2. Run TDE Installer

**Untuk Physical/VM:**
```bash
# Install TDE
sudo ./enable_tde_v3.5.sh

# Ketika ditanya device, masukkan:
Enter device for TDE: /dev/sdb

# Confirm
Continue with TDE setup? yes
```

**Untuk Multipass:**
```bash
# Buat loop device dulu (jika belum ada)
sudo fallocate -l 50G /tde-disk.img
sudo losetup -fP /tde-disk.img

# Atau biarkan script create otomatis
sudo ./enable_tde_v3.5.sh

# Script akan detect Multipass dan tanya:
Create 50GB loop device? yes
```

#### 3. Backup TDE Key (CRITICAL!)
```bash
# WAJIB backup key ke offline storage!
sudo tar czf ~/tde-keys-$(hostname)-$(date +%Y%m%d).tar.gz \
  /opt/pg-ha-cluster/tde/

# Copy ke USB atau secure location
# TANPA key ini, data TIDAK BISA di-recover!
```

#### 4. Verify TDE
```bash
# Check encryption status
sudo cryptsetup status pg_encrypted_data

# Output should show:
# /dev/mapper/pg_encrypted_data is active and is in use.
#   type:    LUKS2
#   cipher:  aes-xts-plain64
#   keysize: 256 bits

# Check mount
mount | grep postgresql

# Check PostgreSQL
systemctl status patroni
```

#### 5. Repeat untuk Semua Node
```bash
# Ulangi langkah 2-4 untuk pg2 dan pg3
# Setiap node punya TDE key sendiri
```

---

## INSTALASI VAULT (OPTIONAL)

### Prerequisites
1. TDE sudah enabled di semua node
2. Vault server sudah running

### Setup Vault Server

#### 1. Install Vault di Node Terpisah
```bash
# Pada vault server (misalnya vault1)
wget -qO- https://apt.releases.hashicorp.com/gpg | \
  gpg --dearmor | sudo tee /usr/share/keyrings/hashicorp-archive-keyring.gpg

echo "deb [signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] \
  https://apt.releases.hashicorp.com $(lsb_release -cs) main" | \
  sudo tee /etc/apt/sources.list.d/hashicorp.list

sudo apt-get update
sudo apt-get install vault
```

#### 2. Configure Vault
```bash
# Create config
sudo mkdir -p /etc/vault.d

sudo tee /etc/vault.d/vault.hcl << EOF
storage "file" {
  path = "/opt/vault/data"
}

listener "tcp" {
  address     = "0.0.0.0:8200"
  tls_disable = 1
}

api_addr = "http://$(hostname -I | awk '{print $1}'):8200"
ui = true
EOF

# Create data directory
sudo mkdir -p /opt/vault/data
sudo chown vault:vault /opt/vault/data
```

#### 3. Start Vault
```bash
sudo systemctl start vault
sudo systemctl enable vault

# Initialize Vault (FIRST TIME ONLY)
export VAULT_ADDR='http://127.0.0.1:8200'
vault operator init -key-shares=5 -key-threshold=3

# Output akan seperti:
# Unseal Key 1: xxx
# Unseal Key 2: xxx
# Unseal Key 3: xxx
# Unseal Key 4: xxx
# Unseal Key 5: xxx
# Initial Root Token: xxx

# BACKUP keys dan token ini! SANGAT PENTING!

# Unseal Vault (perlu 3 dari 5 keys)
vault operator unseal <key1>
vault operator unseal <key2>
vault operator unseal <key3>
```

#### 4. Setup PostgreSQL Secrets
```bash
# Login with root token
vault login <root_token>

# Enable KV secrets engine
vault secrets enable -version=2 -path=postgresql kv

# Create policy for PostgreSQL nodes
vault policy write postgresql-node - << EOF
path "postgresql/data/tde/*" {
  capabilities = ["read"]
}
EOF

# Create tokens for each node
PG1_TOKEN=$(vault token create -policy=postgresql-node -format=json | jq -r .auth.client_token)
PG2_TOKEN=$(vault token create -policy=postgresql-node -format=json | jq -r .auth.client_token)
PG3_TOKEN=$(vault token create -policy=postgresql-node -format=json | jq -r .auth.client_token)

# Save tokens
echo "PG1_TOKEN: $PG1_TOKEN"
echo "PG2_TOKEN: $PG2_TOKEN"
echo "PG3_TOKEN: $PG3_TOKEN"

# Backup tokens!
```

### Integrate Vault dengan PostgreSQL Nodes

#### 1. Download Vault Integration Script
```bash
# File: enable_vault_v3.5.sh sudah tersedia
chmod +x enable_vault_v3.5.sh
```

#### 2. Run pada Setiap Node

**Pada pg1:**
```bash
sudo ./enable_vault_v3.5.sh \
  -v http://192.168.2.95:8200 \
  -t $PG1_TOKEN \
  -n pg1
```

**Pada pg2:**
```bash
sudo ./enable_vault_v3.5.sh \
  -v http://192.168.2.95:8200 \
  -t $PG2_TOKEN \
  -n pg2
```

**Pada pg3:**
```bash
sudo ./enable_vault_v3.5.sh \
  -v http://192.168.2.95:8200 \
  -t $PG3_TOKEN \
  -n pg3
```

#### 3. Verify Vault Integration

**Test key retrieval:**
```bash
export VAULT_ADDR=http://192.168.2.95:8200
export VAULT_TOKEN=$PG1_TOKEN

vault kv get postgresql/tde/pg1
```

**Test auto-unseal:**
```bash
# Reboot node
sudo reboot

# After reboot, check:
systemctl status vault-unseal
cryptsetup status pg_encrypted_data
systemctl status patroni

# All should be running!
```

---

## ARCHITECTURE

### Without TDE & Vault (Default v3.5)
```
  pg1 (Leader)  <-->  pg2 (Replica)  <-->  pg3 (Replica)
    |                     |                      |
  etcd              etcd                   etcd
```

### With TDE Only
```
  pg1 (Leader)  <-->  pg2 (Replica)  <-->  pg3 (Replica)
    |                     |                      |
  LUKS                 LUKS                  LUKS
  TDE                  TDE                   TDE
    |                     |                      |
  etcd              etcd                   etcd
```

### With TDE + Vault
```
                    Vault Server
                         |
        +----------------+----------------+
        |                |                |
  pg1 (Leader)  <-->  pg2 (Replica)  <-->  pg3 (Replica)
    |                     |                      |
  LUKS                 LUKS                  LUKS
  TDE                  TDE                   TDE
  Auto-Unseal      Auto-Unseal           Auto-Unseal
    |                     |                      |
  etcd              etcd                   etcd
```

---

## PERBANDINGAN

| Feature | Without TDE | With TDE | With TDE + Vault |
|---------|-------------|----------|------------------|
| Data Encryption | ❌ | ✅ | ✅ |
| Key Management | N/A | Manual | Centralized |
| Auto-Unseal | N/A | Manual | Automatic |
| Key Rotation | N/A | Manual | Easy |
| Compliance | Basic | Good | Excellent |
| Complexity | Simple | Medium | Medium |
| Setup Time | 15 min | +10 min | +15 min |

---

## USE CASES

### Use Case 1: Development/Testing
- **Recommendation:** Without TDE & Vault
- **Why:** Simpler, faster setup

### Use Case 2: Staging/Pre-Production
- **Recommendation:** With TDE only
- **Why:** Test encryption without complexity

### Use Case 3: Production (Internal)
- **Recommendation:** With TDE only
- **Why:** Good security, simpler operations

### Use Case 4: Production (Bank/Finance)
- **Recommendation:** With TDE + Vault
- **Why:** Maximum security, centralized key management, audit trail

---

## TROUBLESHOOTING

### TDE Issues

**Issue: Device not found**
```bash
# Check available devices
lsblk -e7,11

# For Multipass, create loop device
sudo fallocate -l 50G /tde-disk.img
sudo losetup -fP /tde-disk.img
```

**Issue: LUKS unlock fails**
```bash
# Check key exists
ls -la /opt/pg-ha-cluster/tde/luks-master.key

# Manual unlock
sudo cryptsetup luksOpen \
  --key-file /opt/pg-ha-cluster/tde/luks-master.key \
  /dev/sdb pg_encrypted_data
```

**Issue: PostgreSQL won't start after TDE**
```bash
# Check mount
mount | grep postgresql

# Check ownership
ls -la /var/lib/postgresql/16/main

# Fix ownership
sudo chown -R postgres:postgres /var/lib/postgresql/16/main
```

### Vault Issues

**Issue: Cannot connect to Vault**
```bash
# Check Vault status
systemctl status vault

# Check if unsealed
export VAULT_ADDR=http://vault_ip:8200
vault status

# Unseal if needed
vault operator unseal <key1>
vault operator unseal <key2>
vault operator unseal <key3>
```

**Issue: Token expired**
```bash
# Generate new token on Vault server
vault token create -policy=postgresql-node

# Update on PostgreSQL node
echo "new_token" | sudo tee /opt/pg-ha-cluster/tde/vault-token
```

**Issue: Auto-unseal fails**
```bash
# Check service logs
sudo journalctl -u vault-unseal -n 50

# Test script manually
sudo /usr/local/bin/vault-unseal-luks.sh

# Check fallback to local key
sudo cryptsetup luksOpen \
  --key-file /opt/pg-ha-cluster/tde/luks-master.key \
  /dev/sdb pg_encrypted_data
```

---

## SECURITY NOTES

1. **TDE Keys:**
   - Backup ke multiple offline locations
   - Store di safe deposit box
   - Encrypted USB drives
   - NEVER di cloud unencrypted

2. **Vault Unseal Keys:**
   - Distribute ke trusted personnel
   - Require 3 of 5 untuk unseal
   - Backup securely offline

3. **Vault Tokens:**
   - Rotate regularly (setiap 6 bulan)
   - Use least privilege policies
   - Monitor access logs

4. **Network Security:**
   - Vault di isolated network
   - Firewall rules strict
   - Consider SSL/TLS untuk production

---

## MAINTENANCE

### Key Rotation (TDE)
```bash
# Generate new key
sudo dd if=/dev/urandom of=/tmp/new-key.key bs=512 count=1

# Add to LUKS
sudo cryptsetup luksAddKey /dev/sdb /tmp/new-key.key \
  --key-file /opt/pg-ha-cluster/tde/luks-master.key

# Store in Vault
NEW_KEY_B64=$(base64 -w 0 /tmp/new-key.key)
vault kv put postgresql/tde/pg1 luks_key="$NEW_KEY_B64"

# Remove old key
sudo cryptsetup luksRemoveKey /dev/sdb \
  --key-file /opt/pg-ha-cluster/tde/luks-master.key

# Use new key
sudo mv /tmp/new-key.key /opt/pg-ha-cluster/tde/luks-master.key
```

### Vault Token Rotation
```bash
# On Vault server, create new token
vault token create -policy=postgresql-node

# On PostgreSQL node, update token
echo "new_token" | sudo tee /opt/pg-ha-cluster/tde/vault-token

# Test
sudo systemctl restart vault-unseal
```

---

## SUMMARY

**TDE Optional:**
- Enable jika butuh data encryption at rest
- Setup time: +10 menit per node
- Maintenance: Key backup + rotation

**Vault Optional:**
- Enable jika butuh centralized key management
- Setup time: +15 menit setup + 5 menit per node
- Maintenance: Token rotation + Vault unsealing

**Recommended:**
- Development: NO TDE, NO Vault
- Staging: YES TDE, NO Vault
- Production (Bank): YES TDE, YES Vault

**Files Available:**
- enable_tde_v3.5.sh → TDE installer
- enable_vault_v3.5.sh → Vault integration
- TDE_VAULT_GUIDE.md → This guide
