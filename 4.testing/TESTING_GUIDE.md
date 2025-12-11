# PostgreSQL HA Cluster v3.5 - Complete Testing Guide

## Overview

This guide covers comprehensive testing procedures for PostgreSQL HA Cluster v3.5 including automated test scripts and manual checklist verification.

---

## Files Included

### 1. **PostgreSQL_HA_v3.5_Test_Checklist.docx**
Professional Word document with 72 comprehensive tests organized in a table format with checkboxes.

**Features:**
- Professional formatting with headers and footers
- 72 detailed test cases
- Checkbox format for easy tracking
- Test categories: Installation, Health, Database Ops, Replication, Failover, Backup, Performance, Security, TDE, Vault, PMM
- Results summary section
- Sign-off approval section

### 2. **run_comprehensive_tests.sh**
Automated test suite that runs 32 critical tests and provides detailed results.

**Features:**
- Automated execution
- Color-coded output
- Pass/fail tracking
- Success rate calculation
- Covers: Cluster health, database operations, replication, backup, performance, security, monitoring

---

## Usage

### Option 1: Manual Testing with DOCX Checklist

**Step 1: Open Document**
```bash
# Download and open
libreoffice PostgreSQL_HA_v3.5_Test_Checklist.docx
# Or on Windows/Mac: double-click to open in Word
```

**Step 2: Fill Information**
- Test Date
- Tester Name
- Environment (Physical/VM/Multipass/Cloud)
- Node IPs (pg1, pg2, pg3)

**Step 3: Execute Tests**
- Go through each test row
- Run the command shown in "Command / Script" column
- Verify the "Expected Result"
- Mark checkbox ☑ when test passes

**Step 4: Complete Summary**
- Count passed/failed tests
- Calculate success rate
- Document issues in "Issues & Notes" section
- Get approval signatures

**Time:** ~2-3 hours for complete testing

---

### Option 2: Automated Testing with Script

**Step 1: Run Automated Tests**
```bash
# Make executable
chmod +x run_comprehensive_tests.sh

# Run tests
sudo ./run_comprehensive_tests.sh
```

**Step 2: Review Output**
The script will:
- Run 32 automated tests
- Display results in real-time
- Show pass/fail for each test
- Calculate success rate
- Exit with status code (0 = all pass, 1 = some failed)

**Example Output:**
```
======================================================================
  PostgreSQL HA Cluster v3.5 - Comprehensive Test Suite
  Automated Testing & Simulation
======================================================================

========== SECTION 1: CLUSTER HEALTH TESTS ==========
[10:15:23] INFO Test 1: Checking Patroni status...
[10:15:23] OK TEST 1: PASS - Patroni service is active
[10:15:23] INFO Test 2: Checking etcd status...
[10:15:23] OK TEST 2: PASS - etcd service is active
...

========== TEST SUMMARY ==========
Total Tests:   32
Passed:        32
Failed:        0
Success Rate:  100%

[10:18:45] OK ALL TESTS PASSED! Cluster is healthy and operational.
```

**Time:** ~5 minutes

---

### Option 3: Hybrid Approach (Recommended)

1. **Run automated tests first** to verify basic functionality
2. **Use DOCX checklist** for comprehensive verification including:
   - TDE tests (optional)
   - Vault tests (optional)
   - PMM tests (optional)
   - Advanced failover scenarios
   - Disaster recovery
   - Manual inspection items

**Time:** ~30-45 minutes

---

## Test Categories Explained

### 1. Installation Tests (Tests 1-4)
Verify all nodes installed correctly and cluster formed.

**Key Commands:**
```bash
# Check cluster status
sudo -u postgres patronictl -c /etc/patroni/config.yml list

# Expected: 3 nodes, 1 Leader + 2 Replicas
```

### 2. Cluster Health Tests (Tests 5-9)
Verify etcd cluster, Patroni, PostgreSQL services healthy.

**Key Commands:**
```bash
# Check services
systemctl status patroni etcd

# Check etcd cluster
etcdctl member list
etcdctl endpoint health
```

### 3. Database Operations Tests (Tests 10-13)
Test basic database CRUD operations.

**Key Commands:**
```bash
# Create database
sudo -u postgres psql -c 'CREATE DATABASE testdb;'

# Create table
sudo -u postgres psql -d testdb -c 'CREATE TABLE test (id INT, name TEXT);'

# Insert data
sudo -u postgres psql -d testdb -c "INSERT INTO test VALUES (1, 'test');"

# Query data
sudo -u postgres psql -d testdb -c 'SELECT * FROM test;'
```

### 4. Replication Tests (Tests 14-17)
Verify streaming replication working and data consistency.

**Key Commands:**
```bash
# Check replication status
sudo -u postgres psql -c "SELECT * FROM pg_stat_replication;"

# Check replication lag
sudo -u postgres psql -c "SELECT client_addr, replay_lag FROM pg_stat_replication;"

# Insert test data
sudo -u postgres psql -d testdb -c "INSERT INTO test SELECT generate_series(1, 1000), 'bulk';"

# Verify on replica
# On pg2 or pg3:
psql -d testdb -c 'SELECT count(*) FROM test;'
```

### 5. Failover Tests (Tests 18-23)
Test automatic and manual failover scenarios.

**Key Commands:**
```bash
# Manual switchover
sudo -u postgres patronictl -c /etc/patroni/config.yml switchover --candidate pg2

# Verify new topology
sudo -u postgres patronictl -c /etc/patroni/config.yml list

# Simulate crash (stop patroni on leader)
sudo systemctl stop patroni

# Watch automatic failover (should complete in <30 seconds)
watch -n 1 "sudo -u postgres patronictl -c /etc/patroni/config.yml list"

# Restart failed node
sudo systemctl start patroni
```

### 6. Backup & Recovery Tests (Tests 24-28)
Verify pgBackRest configuration and WAL archiving.

**Key Commands:**
```bash
# Check configuration
cat /etc/pgbackrest.conf

# Create backup
sudo -u postgres pgbackrest backup --stanza=main --type=full

# Verify backup
sudo -u postgres pgbackrest info

# Check archive mode
sudo -u postgres psql -c 'SHOW archive_mode;'
sudo -u postgres psql -c 'SHOW archive_command;'

# Force WAL switch
sudo -u postgres psql -c 'SELECT pg_switch_wal();'
```

### 7. Performance Tests (Tests 29-32)
Test connection pooling and query performance.

**Key Commands:**
```bash
# Install pgbench
sudo apt-get install postgresql-contrib

# Initialize pgbench
sudo -u postgres pgbench -i -s 10 testdb

# Run benchmark
sudo -u postgres pgbench -c 10 -j 2 -t 1000 testdb

# Expected: TPS > 100
```

### 8. TDE Tests (Tests 33-37) - Optional
Verify encryption enabled and working.

**Key Commands:**
```bash
# Check LUKS status
sudo cryptsetup status pg_encrypted_data

# Expected:
# type: LUKS2
# cipher: aes-xts-plain64
# keysize: 256 bits

# Check mount
mount | grep postgresql

# Reboot test
sudo reboot
# After reboot, verify auto-mount
```

### 9. Vault Tests (Tests 38-42) - Optional
Verify Vault integration and auto-unseal.

**Key Commands:**
```bash
# Check Vault status
vault status

# List keys
vault kv list postgresql/tde/

# Get specific key
vault kv get postgresql/tde/pg1

# Test auto-unseal
sudo reboot
# After reboot, check TDE unlocked automatically
```

### 10. PMM Tests (Tests 43-50) - Optional
Verify monitoring web GUI and metrics collection.

**Key Commands:**
```bash
# Check PMM client
pmm-admin status
pmm-admin list

# Access web interface
# Open browser: http://<pmm_server_ip>
# Login: admin / admin

# Navigate dashboards
# Dashboards → PostgreSQL → PostgreSQL Instance Summary

# Check Query Analytics
# Query Analytics → PostgreSQL
```

### 11. Performance Tests (Tests 51-55)
Monitor system resources under load.

**Key Commands:**
```bash
# CPU usage
top
htop

# Memory usage
free -h

# Disk I/O
iostat -x 1

# Active connections
sudo -u postgres psql -c "SELECT count(*) FROM pg_stat_activity;"

# Query performance
sudo -u postgres psql -d testdb -c "EXPLAIN ANALYZE SELECT * FROM test;"
```

### 12. Security Tests (Tests 56-59)
Verify authentication and access controls.

**Key Commands:**
```bash
# Test password authentication
psql -h localhost -U postgres
# Should prompt for password

# Check pg_hba.conf
sudo cat /var/lib/postgresql/16/main/pg_hba.conf

# Check firewall
sudo ufw status

# Test SSL connection (if enabled)
psql "sslmode=require host=localhost user=postgres dbname=postgres"
```

### 13. Disaster Recovery Tests (Tests 60-63)
Simulate failures and recovery scenarios.

**Key Commands:**
```bash
# Simulate node failure
sudo systemctl stop patroni
# Watch cluster recover

# Simulate network partition
sudo iptables -A INPUT -s <pg2_ip> -j DROP
# Watch split-brain handling
sudo iptables -D INPUT -s <pg2_ip> -j DROP

# Test restore
sudo -u postgres pgbackrest restore --stanza=main --delta

# Test PITR
sudo -u postgres pgbackrest restore --stanza=main --type=time --target='2024-01-15 10:30:00'
```

---

## Interpreting Results

### Automated Test Script Results

**100% Pass Rate:**
```
Total Tests:   32
Passed:        32
Failed:        0
Success Rate:  100%
```
✅ Cluster is production-ready

**90-99% Pass Rate:**
```
Total Tests:   32
Passed:        30
Failed:        2
Success Rate:  94%
```
⚠️ Minor issues, review failed tests

**<90% Pass Rate:**
```
Total Tests:   32
Passed:        25
Failed:        7
Success Rate:  78%
```
❌ Major issues, investigate thoroughly

---

## Common Issues & Solutions

### Issue 1: Patroni Not Running
```bash
# Check logs
sudo journalctl -u patroni -n 50

# Common fix
sudo systemctl restart etcd
sleep 5
sudo systemctl restart patroni
```

### Issue 2: Replication Lag High
```bash
# Check network
ping <replica_ip>

# Check disk I/O
iostat -x 1

# Check WAL sender
sudo -u postgres psql -c "SELECT * FROM pg_stat_replication;"
```

### Issue 3: Backup Fails
```bash
# Check permissions
ls -la /var/lib/pgbackrest/

# Check configuration
cat /etc/pgbackrest.conf

# Test manually
sudo -u postgres pgbackrest check
```

### Issue 4: PMM Not Showing Data
```bash
# Check PMM client
pmm-admin status

# Check service
pmm-admin list

# Restart
sudo systemctl restart pmm-agent
```

---

## Best Practices

### Before Testing:
1. **Backup data** if testing on production-like environment
2. **Document baseline** metrics (CPU, memory, disk)
3. **Notify team** about testing window
4. **Prepare rollback** plan

### During Testing:
1. **Follow order** in checklist
2. **Document anomalies** immediately
3. **Take screenshots** of dashboards
4. **Save logs** if tests fail

### After Testing:
1. **Complete summary** section
2. **Get approvals** from team lead
3. **Archive results** for compliance
4. **Update documentation** if issues found

---

## Test Schedule Recommendations

### Development Environment:
- **Daily:** Automated test script
- **Weekly:** Full manual checklist
- **Monthly:** Disaster recovery tests

### Staging Environment:
- **Before each deployment:** Full checklist
- **Weekly:** Automated tests
- **Monthly:** Performance testing

### Production Environment:
- **Daily:** Health checks (Tests 5-9)
- **Weekly:** Automated test script
- **Quarterly:** Full checklist with DR tests
- **After any changes:** Relevant test section

---

## Compliance & Documentation

### For UU PDP No. 27/2022 Compliance:

**Required Tests:**
- Security tests (56-59) - MANDATORY
- TDE tests (33-37) - MANDATORY for sensitive data
- Backup tests (24-28) - MANDATORY
- Access control verification

**Documentation:**
- Save completed DOCX checklist
- Archive test results
- Document any failures and resolutions
- Get management approval signatures

### For Production Readiness:

**Minimum Requirements:**
- 100% pass on automated tests
- 95% pass on full checklist
- All critical tests (marked "CRITICAL") must pass
- Disaster recovery successfully tested

---

## Summary

**Quick Start:**
```bash
# 1. Run automated tests (5 minutes)
sudo ./run_comprehensive_tests.sh

# 2. If all pass, ready for basic use
# 3. For production, complete full DOCX checklist (2-3 hours)
# 4. Document results and get approvals
```

**Files:**
- `PostgreSQL_HA_v3.5_Test_Checklist.docx` - Manual checklist
- `run_comprehensive_tests.sh` - Automated tests
- `TESTING_GUIDE.md` - This guide

**Support:**
- Review logs: `sudo journalctl -u patroni -f`
- Check cluster: `patronictl list`
- Monitor: PMM Web GUI at http://pmm_server_ip

---

**Version:** 3.5 Final  
**Last Updated:** December 2025  
**Status:** Production Ready
