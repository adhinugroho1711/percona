# PostgreSQL HA Cluster v3.5 - PMM Monitoring Guide

## OVERVIEW

PMM (Percona Monitoring and Management) adalah platform monitoring open-source untuk PostgreSQL dengan web-based GUI yang powerful.

### Features:
- **Real-time monitoring** PostgreSQL metrics
- **Query Analytics** - slow query tracking
- **Visual dashboards** dengan Grafana
- **Alerting** untuk anomali
- **Historical data** tracking
- **Multi-node** cluster monitoring

### Architecture:
```
PMM Server (Web GUI)
        |
        +--- PMM Client (pg1)
        +--- PMM Client (pg2)
        +--- PMM Client (pg3)
```

---

## REQUIREMENTS

### PMM Server Node:
- CPU: 2 cores
- RAM: 4 GB (minimum), 8 GB (recommended)
- Disk: 50 GB
- Docker installed
- OS: Ubuntu 24.04 LTS

### PMM Client (PostgreSQL Nodes):
- PMM Client package
- Network access ke PMM Server (port 443)
- PostgreSQL monitoring user

---

## INSTALLATION

### Step 1: Setup PMM Server

Buat VM/node terpisah untuk PMM Server:

**Specs:**
- Hostname: pmm-server
- IP: 192.168.2.99 (contoh)
- CPU: 2 cores
- RAM: 4 GB
- Disk: 50 GB

**Install:**
```bash
# Download script
chmod +x setup_pmm_v3.5.sh

# Install PMM Server
sudo ./setup_pmm_v3.5.sh -m server
```

**Output:**
```
======================================================================
PMM Server Installation Complete!
======================================================================

Web Interface:
  URL:      http://192.168.2.99
  Username: admin
  Password: admin

Next Steps:
1. Access web interface
2. Login and change password
3. Install PMM Client on PostgreSQL nodes
======================================================================
```

**Time:** ~5 minutes

---

### Step 2: Access PMM Web GUI

1. **Open browser:**
   ```
   http://192.168.2.99
   ```

2. **Login:**
   - Username: `admin`
   - Password: `admin`

3. **Change Password:**
   - First login akan prompt untuk ganti password
   - Gunakan password yang kuat!

4. **Verify:**
   - Dashboard akan terbuka
   - Home → PMM Inventory
   - Seharusnya masih kosong (belum ada nodes)

---

### Step 3: Install PMM Client on PostgreSQL Nodes

**Pada setiap PostgreSQL node (pg1, pg2, pg3):**

```bash
# Download script (jika belum)
chmod +x setup_pmm_v3.5.sh

# Install PMM Client
sudo ./setup_pmm_v3.5.sh -m client -s 192.168.2.99

# With custom monitoring user (optional)
sudo ./setup_pmm_v3.5.sh -m client -s 192.168.2.99 -u monitor -p secret123
```

**Output:**
```
======================================================================
PMM Client Installation Complete!
======================================================================

Node: pg1
PMM Server: 192.168.2.99

Registered Services:
Service type  Service name       Address and port  Service ID
PostgreSQL    pg1-postgres       10.6.132.175:5432 /service_id/xxx

Access Monitoring: http://192.168.2.99
======================================================================
```

**Time:** ~3 minutes per node

---

### Step 4: Verify Monitoring

1. **Refresh PMM Web GUI:**
   ```
   http://192.168.2.99
   ```

2. **Check Inventory:**
   - Home → PMM Inventory
   - Should see: pg1, pg2, pg3

3. **View Dashboard:**
   - Dashboards → PostgreSQL → PostgreSQL Instance Summary
   - Select node: pg1, pg2, or pg3

4. **Query Analytics:**
   - Query Analytics → PostgreSQL
   - View slow queries and performance

---

## MULTIPASS SETUP

### Create PMM Server VM

```bash
# Create PMM Server VM
multipass launch --name pmm-server --cpus 2 --memory 4G --disk 50G 24.04

# Get IP
multipass list

# Example output:
# pmm-server  Running  10.6.132.99  Ubuntu 24.04 LTS

# Shell into VM
multipass shell pmm-server

# Install PMM Server
sudo ./setup_pmm_v3.5.sh -m server
```

### Install Client on PostgreSQL VMs

```bash
# On each pg1, pg2, pg3
multipass shell pg1

# Install PMM Client
sudo ./setup_pmm_v3.5.sh -m client -s 10.6.132.99
```

---

## PMM WEB INTERFACE

### Main Sections:

#### 1. **Home Dashboard**
- System overview
- Node inventory
- Service status

#### 2. **PostgreSQL Dashboards**
Available dashboards:
- **PostgreSQL Instance Summary** - Overall health
- **PostgreSQL Instance Overview** - Detailed metrics
- **PostgreSQL Database Overview** - Per-database stats
- **PostgreSQL Table Details** - Table-level metrics
- **PostgreSQL Query Analytics** - Slow query tracking

#### 3. **Query Analytics (QAN)**
- Real-time query performance
- Slow query identification
- Query execution plans
- Historical query trends

#### 4. **Alerting**
- Configure alerts
- Email notifications
- Slack integration

#### 5. **Settings**
- User management
- API keys
- Data retention
- Backup configuration

---

## KEY METRICS MONITORED

### Database Metrics:
- Connections (active, idle, total)
- Transactions per second (TPS)
- Queries per second (QPS)
- Database size
- Table sizes
- Index usage

### Performance Metrics:
- Query response time
- Cache hit ratio
- Checkpoint statistics
- WAL generation rate
- Replication lag

### System Metrics:
- CPU usage
- Memory usage
- Disk I/O
- Network traffic

### Replication Metrics:
- Replication lag
- Streaming status
- Replay lag
- Write-ahead log (WAL) position

---

## QUERY ANALYTICS (QAN)

### Accessing QAN:

1. **Navigate:**
   ```
   PMM Web → Query Analytics
   ```

2. **Filter:**
   - Time range: Last 1 hour, 24 hours, etc.
   - Database: Select specific database
   - Node: Select pg1, pg2, or pg3

3. **View Details:**
   - Query fingerprint
   - Execution count
   - Average time
   - Max time
   - Total time

4. **Optimize:**
   - Identify slow queries
   - View EXPLAIN plans
   - Optimize indexes

---

## ALERTING

### Configure Alerts:

1. **Navigate to Alerting:**
   ```
   PMM Web → Alerting → Alert Rules
   ```

2. **Create Alert Rule:**
   ```
   Name: High Replication Lag
   Condition: replication_lag > 10 seconds
   Action: Send notification
   ```

3. **Configure Notification:**
   - Email
   - Slack
   - PagerDuty
   - Webhook

4. **Common Alerts:**
   - Replication lag > threshold
   - Disk usage > 80%
   - CPU usage > 90%
   - Connection pool exhausted
   - Slow queries detected

---

## DASHBOARDS

### PostgreSQL Instance Summary

**Metrics Displayed:**
- QPS (Queries Per Second)
- TPS (Transactions Per Second)
- Connections
- Shared Buffers Usage
- Checkpoint Stats
- Locks

**How to Access:**
```
Dashboards → PostgreSQL → PostgreSQL Instance Summary
```

### PostgreSQL Query Analytics

**Features:**
- Top queries by execution time
- Query fingerprinting
- Execution plans
- Query metrics

**How to Access:**
```
Query Analytics → Select time range → Filter by database
```

---

## COMMON OPERATIONS

### Check PMM Status

**On PMM Server:**
```bash
# Check Docker container
docker ps | grep pmm-server

# View logs
docker logs pmm-server

# Restart PMM Server
docker restart pmm-server
```

**On PostgreSQL Nodes:**
```bash
# Check PMM Client status
pmm-admin status

# List registered services
pmm-admin list

# View summary
pmm-admin summary
```

### Add New PostgreSQL Node

```bash
# On new node
sudo ./setup_pmm_v3.5.sh -m client -s 192.168.2.99

# Verify in PMM Web GUI
# Home → PMM Inventory → Should see new node
```

### Remove Node

```bash
# On PostgreSQL node
pmm-admin remove postgresql <service-name>

# Example
pmm-admin remove postgresql pg1-postgres
```

### Update PMM

**Update Server:**
```bash
# Pull latest image
docker pull percona/pmm-server:2

# Stop old container
docker stop pmm-server
docker rm pmm-server

# Start new container (data persists)
docker run -d \
    --name pmm-server \
    --restart always \
    -p 80:80 \
    -p 443:443 \
    -v pmm-data:/srv \
    percona/pmm-server:2
```

**Update Client:**
```bash
sudo apt-get update
sudo apt-get upgrade pmm2-client
```

---

## TROUBLESHOOTING

### Issue: Cannot access PMM Web GUI

**Check:**
```bash
# PMM Server running?
docker ps | grep pmm-server

# Firewall blocking?
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp

# Container logs
docker logs pmm-server
```

### Issue: No data in dashboards

**Check:**
```bash
# PMM Client registered?
pmm-admin list

# PostgreSQL running?
systemctl status patroni

# Network connectivity
ping <pmm_server_ip>
curl http://<pmm_server_ip>/ping
```

### Issue: Replication lag not showing

**Ensure:**
```bash
# Monitoring user has permissions
sudo -u postgres psql -c "GRANT pg_monitor TO pmm;"

# pg_stat_monitor installed
sudo -u postgres psql -c "CREATE EXTENSION IF NOT EXISTS pg_stat_monitor;"
```

### Issue: High memory usage on PMM Server

**Solutions:**
```bash
# Reduce data retention
# PMM Web → Settings → Data Retention
# Set to 7 days instead of 30 days

# Increase PMM Server RAM
# Recommended: 8 GB for production
```

---

## BEST PRACTICES

### 1. **Separate PMM Server**
- Don't run PMM Server on PostgreSQL nodes
- Use dedicated VM/container
- Recommended: 8 GB RAM for production

### 2. **Data Retention**
- Default: 30 days
- Adjust based on disk space
- Archive important metrics

### 3. **Regular Backups**
```bash
# Backup PMM Server data
docker run --rm \
    -v pmm-data:/srv \
    -v $(pwd):/backup \
    ubuntu tar czf /backup/pmm-backup.tar.gz /srv
```

### 4. **Security**
- Change default admin password
- Use HTTPS in production
- Restrict network access
- Regular updates

### 5. **Monitoring Strategy**
- Set up alerts for critical metrics
- Review QAN daily
- Monitor replication lag
- Track query performance trends

---

## INTEGRATION WITH CONFIG.SH

Add to your **config.sh**:

```bash
# PMM Configuration
PMM_SERVER_IP="192.168.2.99"
PMM_MONITOR_USER="pmm"
PMM_MONITOR_PASS="pmm_password"

export PMM_SERVER_IP PMM_MONITOR_USER PMM_MONITOR_PASS

# Helper function
setup_pmm_monitoring() {
    echo "Setting up PMM monitoring..."
    sudo ./setup_pmm_v3.5.sh -m client \
        -s $PMM_SERVER_IP \
        -u $PMM_MONITOR_USER \
        -p $PMM_MONITOR_PASS
}
```

**Usage:**
```bash
source config.sh
setup_pmm_monitoring
```

---

## COMPLETE INSTALLATION FLOW

### Full Setup (4 nodes: pmm-server + pg1 + pg2 + pg3)

```bash
# 1. Create PMM Server VM
multipass launch --name pmm-server --cpus 2 --memory 4G --disk 50G 24.04

# 2. Install PMM Server
multipass shell pmm-server
sudo ./setup_pmm_v3.5.sh -m server
# Note the IP: 10.6.132.99
exit

# 3. Install PostgreSQL HA (if not done)
# ... follow main installation steps

# 4. Install PMM Client on pg1
multipass shell pg1
sudo ./setup_pmm_v3.5.sh -m client -s 10.6.132.99
exit

# 5. Install PMM Client on pg2
multipass shell pg2
sudo ./setup_pmm_v3.5.sh -m client -s 10.6.132.99
exit

# 6. Install PMM Client on pg3
multipass shell pg3
sudo ./setup_pmm_v3.5.sh -m client -s 10.6.132.99
exit

# 7. Access PMM Web GUI
# Open browser: http://10.6.132.99
# Login: admin / admin
# View dashboards!
```

**Total Time:** ~20 minutes

---

## SCREENSHOTS GUIDE

### What You'll See:

**1. Login Page:**
```
PMM Login
Username: [admin]
Password: [****]
[Login Button]
```

**2. Home Dashboard:**
```
+----------------------------------+
| Nodes: 3                         |
| Services: 3 PostgreSQL           |
| Alerts: 0 Active                 |
+----------------------------------+
```

**3. PostgreSQL Instance Summary:**
```
+----------------------------------+
| QPS: 150 queries/sec             |
| TPS: 45 transactions/sec         |
| Connections: 12/100              |
| Replication Lag: 0.5s            |
+----------------------------------+
| [CPU Graph]                      |
| [Memory Graph]                   |
| [Disk I/O Graph]                 |
+----------------------------------+
```

**4. Query Analytics:**
```
Top Queries:
1. SELECT * FROM orders WHERE... (2.5s avg)
2. UPDATE users SET... (1.8s avg)
3. INSERT INTO logs... (0.5s avg)
```

---

## SUMMARY

**PMM Monitoring Features:**
- ✅ Real-time PostgreSQL metrics
- ✅ Query performance analytics
- ✅ Visual dashboards (Grafana)
- ✅ Alerting system
- ✅ Multi-node cluster monitoring
- ✅ Historical data tracking
- ✅ Free & Open Source

**Setup Time:**
- PMM Server: 5 minutes
- PMM Client per node: 3 minutes
- Total: ~15 minutes for 3-node cluster

**Resource Usage:**
- PMM Server: 2 CPU, 4 GB RAM, 50 GB disk
- PMM Client: Minimal overhead (<100 MB RAM)

**Access:**
- Web GUI: http://pmm_server_ip
- Default: admin / admin
- Change password on first login

---

**Version:** 3.5 with PMM Support  
**File:** setup_pmm_v3.5.sh  
**Documentation:** PMM_MONITORING_GUIDE.md  
**Status:** Production Ready  
**Cost:** FREE (Open Source)
