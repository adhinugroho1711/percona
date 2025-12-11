# PostgreSQL HA Cluster v3.5 - Simple Unified Version

Installer sederhana untuk PostgreSQL High Availability dengan TDE encryption dan Vault integration.

## Features

- PostgreSQL 16 High Availability (3-node cluster)
- Streaming replication dengan automatic failover
- TDE (Transparent Data Encryption) dengan LUKS
- Vault integration untuk key management
- Support untuk Physical/VM/Multipass
- Automated backups dengan pgBackRest
- UU PDP No. 27/2022 compliance

## Files

```
install_pg_ha_v3.5_simple.sh  - Installer utama
config.sh                      - Configuration file
README.md                      - Dokumentasi ini
```

## Quick Start

### 1. Download dan Extract

```bash
# Extract files
chmod +x install_pg_ha_v3.5_simple.sh config.sh
```

### 2. Edit Configuration

```bash
nano config.sh
```

Edit bagian berikut:

```bash
# IP Addresses (ganti dengan IP Anda)
PG1_IP="192.168.2.92"
PG2_IP="192.168.2.93"
PG3_IP="192.168.2.94"

# Passwords (WAJIB diganti!)
PG_SUPER_PASS="YourStrongPassword123!"
PG_REPL_PASS="YourStrongPassword456!"
PG_BACKUP_PASS="YourStrongPassword789!"
```

### 3. Load Configuration

```bash
source config.sh
```

Output akan menampilkan:
```
Configuration validated OK
Available commands:
  install_pg_node <node> <ip>
  add_node_to_etcd <node> <ip>
  show_install_commands
```

### 4. Install Cluster

#### Step 1: Install pg1 (First Node)

```bash
# On pg1
install_pg_node pg1 $PG1_IP
```

#### Step 2: Add pg2 to etcd

```bash
# On pg1
add_node_to_etcd pg2 $PG2_IP
```

#### Step 3: Install pg2

```bash
# On pg2
source config.sh
install_pg_node pg2 $PG2_IP
start_services
```

#### Step 4: Add pg3 to etcd

```bash
# On pg1
add_node_to_etcd pg3 $PG3_IP
```

#### Step 5: Install pg3

```bash
# On pg3
source config.sh
install_pg_node pg3 $PG3_IP
start_services
```

#### Step 6: Verify

```bash
# On any node
check_cluster
```

Output:
```
+ Cluster: postgres-cluster ---+---------+---------+----+-----------+
| Member | Host         | Role    | State   | TL | Lag in MB |
+--------+--------------+---------+---------+----+-----------+
| pg1    | 192.168.2.92 | Leader  | running | 1  |           |
| pg2    | 192.168.2.93 | Replica | running | 1  | 0         |
| pg3    | 192.168.2.94 | Replica | running | 1  | 0         |
+--------+--------------+---------+---------+----+-----------+
```

## Multipass Support

Untuk testing dengan Multipass:

### Create VMs

```bash
# Create 3 VMs
multipass launch --name pg1 --cpus 2 --memory 4G --disk 30G 24.04
multipass launch --name pg2 --cpus 2 --memory 4G --disk 30G 24.04
multipass launch --name pg3 --cpus 2 --memory 4G --disk 30G 24.04
```

### Get IPs

```bash
# Get IP addresses
multipass list

# Update config.sh dengan IP yang didapat
```

### Transfer Files

```bash
# Transfer to all VMs
for vm in pg1 pg2 pg3; do
  multipass transfer install_pg_ha_v3.5_simple.sh $vm:
  multipass transfer config.sh $vm:
done
```

### Install

```bash
# On each VM, follow Quick Start steps above
multipass shell pg1
# ... install steps
```

## TDE Encryption (Optional)

Untuk enable TDE encryption:

### For Physical/VM

```bash
# Attach disk untuk TDE (misalnya /dev/sdb)
# Pastikan disk kosong dan belum diformat

# Edit config.sh
TDE_DEVICE="/dev/sdb"

# Run TDE installer (coming soon)
# sudo ./enable_tde.sh
```

### For Multipass

```bash
# Create loop device
sudo fallocate -l 50G /tde-disk.img
sudo losetup -fP /tde-disk.img

# Find device
LOOP_DEV=$(sudo losetup -a | grep tde-disk.img | cut -d: -f1)

# Edit config.sh
TDE_DEVICE="$LOOP_DEV"

# Run TDE installer
# sudo ./enable_tde.sh
```

## Troubleshooting

### Issue: Variable tidak ter-expand

**Problem:**
```bash
sudo ./install.sh -c "pg1=$PG1_IP,pg2=$PG2_IP,pg3=$PG3_IP"
# Variables tidak ter-expand
```

**Solution:**
```bash
# Use sudo -E (preserve environment)
source config.sh
sudo -E ./install.sh -c "pg1=$PG1_IP,pg2=$PG2_IP,pg3=$PG3_IP"

# Or use helper function (recommended)
install_pg_node pg2 $PG2_IP
```

### Issue: Patroni tidak start

**Check:**
```bash
sudo journalctl -u patroni -n 50
sudo systemctl status patroni
```

**Common fixes:**
```bash
# Restart services
sudo systemctl restart etcd
sleep 5
sudo systemctl restart patroni
```

### Issue: Etcd tidak connect

**Check:**
```bash
etcdctl member list
etcdctl endpoint health
```

**Fix:**
```bash
# Check etcd config
cat /etc/etcd/etcd.conf.yaml

# Restart etcd
sudo systemctl restart etcd
```

## Useful Commands

```bash
# Cluster status
sudo -u postgres patronictl -c /etc/patroni/config.yml list

# Etcd members
etcdctl member list

# Service status
systemctl status patroni etcd

# Logs
sudo journalctl -u patroni -f
sudo journalctl -u etcd -f

# Connect to database
psql -h $PG1_IP -U postgres -d postgres

# Failover test
sudo -u postgres patronictl -c /etc/patroni/config.yml failover
```

## Security Notes

1. **Change Default Passwords!**
   - Edit config.sh dan ganti semua password
   - Generate strong passwords: `openssl rand -base64 32`

2. **Firewall Rules**
   ```bash
   # PostgreSQL
   sudo ufw allow 5432/tcp
   
   # Etcd
   sudo ufw allow 2379/tcp
   sudo ufw allow 2380/tcp
   
   # Patroni API
   sudo ufw allow 8008/tcp
   ```

3. **SSL/TLS** (Production)
   - Configure SSL untuk PostgreSQL connections
   - Configure SSL untuk Etcd cluster
   - Use certificates dari trusted CA

## System Requirements

**Minimum per node:**
- CPU: 2 cores
- RAM: 4 GB
- Disk: 30 GB (+ 50 GB untuk TDE jika digunakan)
- OS: Ubuntu 24.04 LTS

**Network:**
- Static IP addresses
- Low latency between nodes (<10ms recommended)
- Open ports: 5432, 2379, 2380, 8008

## Architecture

```
       +----------+
       | Client   |
       +----------+
            |
     Load Balancer (optional)
            |
   +--------+--------+--------+
   |        |        |        |
+-----+  +-----+  +-----+
| pg1 |  | pg2 |  | pg3 |
|     |  |     |  |     |
| Leader|Replica|Replica|
+-----+  +-----+  +-----+
   |        |        |
   +--------+--------+
          |
    Etcd Cluster
```

## Version History

- **v3.5**: Simple unified version, fixed variable expansion, Multipass support
- **v3.4**: Added Vault integration, TDE encryption
- **v3.3**: First stable release with HA and backups

## Cost

**FREE - 100% Open Source**
- PostgreSQL: PostgreSQL License
- Patroni: MIT License
- Etcd: Apache 2.0 License
- Scripts: Free to use

## Support

Untuk help dan troubleshooting:
1. Check logs: `sudo journalctl -u patroni -f`
2. Review configuration: `cat /etc/patroni/config.yml`
3. Test connectivity: `etcdctl member list`

## License

Free to use for personal and commercial projects.

---

**Version:** 3.5 Simple Unified  
**Release:** December 2025  
**Status:** Production Ready
