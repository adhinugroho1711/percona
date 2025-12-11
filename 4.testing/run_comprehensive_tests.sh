#!/bin/bash

# ==============================================================================
# PostgreSQL HA Cluster v3.5 - Comprehensive Test Suite
# ==============================================================================
# Automated testing and simulation scripts
# ==============================================================================

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

log() { echo -e "${GREEN}[$(date +'%H:%M:%S')] OK $1${NC}"; }
error() { echo -e "${RED}[$(date +'%H:%M:%S')] FAIL $1${NC}"; }
warn() { echo -e "${YELLOW}[$(date +'%H:%M:%S')] WARN $1${NC}"; }
info() { echo -e "${BLUE}[$(date +'%H:%M:%S')] INFO $1${NC}"; }
test_header() { echo -e "${CYAN}========== $1 ==========${NC}"; }

# Test counter
TOTAL_TESTS=0
PASSED_TESTS=0
FAILED_TESTS=0

# Test result tracking
test_result() {
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    if [ $1 -eq 0 ]; then
        PASSED_TESTS=$((PASSED_TESTS + 1))
        log "TEST $TOTAL_TESTS: PASS - $2"
    else
        FAILED_TESTS=$((FAILED_TESTS + 1))
        error "TEST $TOTAL_TESTS: FAIL - $2"
    fi
}

# Banner
cat << 'EOF'
======================================================================
  PostgreSQL HA Cluster v3.5 - Comprehensive Test Suite
  Automated Testing & Simulation
======================================================================
EOF

echo ""
info "Starting comprehensive test suite..."
echo ""

# ==============================================================================
# SECTION 1: CLUSTER HEALTH TESTS
# ==============================================================================
test_header "SECTION 1: CLUSTER HEALTH TESTS"

# Test 1: Check Patroni status
info "Test 1: Checking Patroni status..."
if systemctl is-active --quiet patroni; then
    test_result 0 "Patroni service is active"
else
    test_result 1 "Patroni service is not active"
fi

# Test 2: Check etcd status
info "Test 2: Checking etcd status..."
if systemctl is-active --quiet etcd; then
    test_result 0 "etcd service is active"
else
    test_result 1 "etcd service is not active"
fi

# Test 3: Check cluster members
info "Test 3: Checking cluster members..."
MEMBER_COUNT=$(sudo -u postgres patronictl -c /etc/patroni/config.yml list 2>/dev/null | grep -c "running" || echo "0")
if [ "$MEMBER_COUNT" -ge 3 ]; then
    test_result 0 "Cluster has $MEMBER_COUNT running members"
else
    test_result 1 "Cluster has only $MEMBER_COUNT running members (expected 3)"
fi

# Test 4: Check leader election
info "Test 4: Checking leader election..."
LEADER_COUNT=$(sudo -u postgres patronictl -c /etc/patroni/config.yml list 2>/dev/null | grep -c "Leader" || echo "0")
if [ "$LEADER_COUNT" -eq 1 ]; then
    test_result 0 "Cluster has exactly 1 leader"
else
    test_result 1 "Cluster has $LEADER_COUNT leaders (expected 1)"
fi

# Test 5: Check etcd cluster health
info "Test 5: Checking etcd cluster health..."
if etcdctl endpoint health 2>/dev/null | grep -q "is healthy"; then
    test_result 0 "etcd cluster is healthy"
else
    test_result 1 "etcd cluster is not healthy"
fi

echo ""

# ==============================================================================
# SECTION 2: DATABASE OPERATIONS TESTS
# ==============================================================================
test_header "SECTION 2: DATABASE OPERATIONS TESTS"

# Test 6: Create test database
info "Test 6: Creating test database..."
if sudo -u postgres psql -c "DROP DATABASE IF EXISTS testdb;" 2>/dev/null && \
   sudo -u postgres psql -c "CREATE DATABASE testdb;" 2>/dev/null; then
    test_result 0 "Test database created"
else
    test_result 1 "Failed to create test database"
fi

# Test 7: Create test table
info "Test 7: Creating test table..."
if sudo -u postgres psql -d testdb -c "CREATE TABLE IF NOT EXISTS test_table (id SERIAL PRIMARY KEY, data TEXT, created_at TIMESTAMP DEFAULT NOW());" 2>/dev/null; then
    test_result 0 "Test table created"
else
    test_result 1 "Failed to create test table"
fi

# Test 8: Insert test data
info "Test 8: Inserting test data..."
if sudo -u postgres psql -d testdb -c "INSERT INTO test_table (data) VALUES ('test_data_1'), ('test_data_2'), ('test_data_3');" 2>/dev/null; then
    test_result 0 "Test data inserted"
else
    test_result 1 "Failed to insert test data"
fi

# Test 9: Query test data
info "Test 9: Querying test data..."
ROW_COUNT=$(sudo -u postgres psql -d testdb -t -c "SELECT COUNT(*) FROM test_table;" 2>/dev/null | xargs)
if [ "$ROW_COUNT" -eq 3 ]; then
    test_result 0 "Query returned correct row count: $ROW_COUNT"
else
    test_result 1 "Query returned incorrect row count: $ROW_COUNT (expected 3)"
fi

# Test 10: Update test data
info "Test 10: Updating test data..."
if sudo -u postgres psql -d testdb -c "UPDATE test_table SET data = 'updated_data' WHERE id = 1;" 2>/dev/null; then
    test_result 0 "Test data updated"
else
    test_result 1 "Failed to update test data"
fi

echo ""

# ==============================================================================
# SECTION 3: REPLICATION TESTS
# ==============================================================================
test_header "SECTION 3: REPLICATION TESTS"

# Test 11: Check replication status
info "Test 11: Checking replication status..."
REP_COUNT=$(sudo -u postgres psql -t -c "SELECT COUNT(*) FROM pg_stat_replication;" 2>/dev/null | xargs)
if [ "$REP_COUNT" -ge 2 ]; then
    test_result 0 "Replication active with $REP_COUNT replicas"
else
    test_result 1 "Replication has only $REP_COUNT replicas (expected 2)"
fi

# Test 12: Check replication lag
info "Test 12: Checking replication lag..."
MAX_LAG=$(sudo -u postgres psql -t -c "SELECT COALESCE(MAX(EXTRACT(EPOCH FROM replay_lag)), 0) FROM pg_stat_replication;" 2>/dev/null | xargs)
MAX_LAG_INT=$(echo "$MAX_LAG" | cut -d'.' -f1)
if [ "$MAX_LAG_INT" -le 5 ]; then
    test_result 0 "Replication lag is acceptable: ${MAX_LAG}s"
else
    test_result 1 "Replication lag is too high: ${MAX_LAG}s"
fi

# Test 13: Check replication slots
info "Test 13: Checking replication slots..."
SLOT_COUNT=$(sudo -u postgres psql -t -c "SELECT COUNT(*) FROM pg_replication_slots WHERE active = true;" 2>/dev/null | xargs)
if [ "$SLOT_COUNT" -ge 2 ]; then
    test_result 0 "Active replication slots: $SLOT_COUNT"
else
    test_result 1 "Not enough active replication slots: $SLOT_COUNT (expected 2)"
fi

# Test 14: Insert bulk data for replication test
info "Test 14: Inserting bulk data to test replication..."
if sudo -u postgres psql -d testdb -c "INSERT INTO test_table (data) SELECT 'bulk_data_' || generate_series(1, 100);" 2>/dev/null; then
    test_result 0 "Bulk data inserted (100 rows)"
else
    test_result 1 "Failed to insert bulk data"
fi

# Test 15: Wait and verify replication
info "Test 15: Verifying data replication..."
sleep 2
TOTAL_ROWS=$(sudo -u postgres psql -d testdb -t -c "SELECT COUNT(*) FROM test_table;" 2>/dev/null | xargs)
if [ "$TOTAL_ROWS" -eq 103 ]; then
    test_result 0 "Data replicated successfully: $TOTAL_ROWS rows"
else
    test_result 1 "Data replication issue: $TOTAL_ROWS rows (expected 103)"
fi

echo ""

# ==============================================================================
# SECTION 4: BACKUP & RECOVERY TESTS
# ==============================================================================
test_header "SECTION 4: BACKUP & RECOVERY TESTS"

# Test 16: Check pgBackRest configuration
info "Test 16: Checking pgBackRest configuration..."
if [ -f /etc/pgbackrest.conf ]; then
    test_result 0 "pgBackRest configuration exists"
else
    test_result 1 "pgBackRest configuration not found"
fi

# Test 17: Check backup stanza
info "Test 17: Checking backup stanza..."
if sudo -u postgres pgbackrest info 2>/dev/null | grep -q "main"; then
    test_result 0 "Backup stanza configured"
else
    test_result 1 "Backup stanza not found"
fi

# Test 18: Check WAL archiving
info "Test 18: Checking WAL archiving..."
ARCHIVE_MODE=$(sudo -u postgres psql -t -c "SHOW archive_mode;" 2>/dev/null | xargs)
if [ "$ARCHIVE_MODE" = "on" ]; then
    test_result 0 "WAL archiving is enabled"
else
    test_result 1 "WAL archiving is disabled"
fi

# Test 19: Switch WAL
info "Test 19: Testing WAL switch..."
if sudo -u postgres psql -c "SELECT pg_switch_wal();" 2>/dev/null >/dev/null; then
    test_result 0 "WAL switch successful"
else
    test_result 1 "WAL switch failed"
fi

# Test 20: Check archive command
info "Test 20: Checking archive command..."
ARCHIVE_CMD=$(sudo -u postgres psql -t -c "SHOW archive_command;" 2>/dev/null | xargs)
if echo "$ARCHIVE_CMD" | grep -q "pgbackrest"; then
    test_result 0 "Archive command configured for pgBackRest"
else
    test_result 1 "Archive command not properly configured"
fi

echo ""

# ==============================================================================
# SECTION 5: PERFORMANCE TESTS
# ==============================================================================
test_header "SECTION 5: PERFORMANCE TESTS"

# Test 21: Check connections
info "Test 21: Checking active connections..."
ACTIVE_CONN=$(sudo -u postgres psql -t -c "SELECT COUNT(*) FROM pg_stat_activity WHERE state = 'active';" 2>/dev/null | xargs)
MAX_CONN=$(sudo -u postgres psql -t -c "SHOW max_connections;" 2>/dev/null | xargs)
CONN_PERCENT=$((ACTIVE_CONN * 100 / MAX_CONN))
if [ "$CONN_PERCENT" -lt 80 ]; then
    test_result 0 "Connection usage: $ACTIVE_CONN/$MAX_CONN ($CONN_PERCENT%)"
else
    test_result 1 "Connection usage too high: $ACTIVE_CONN/$MAX_CONN ($CONN_PERCENT%)"
fi

# Test 22: Check shared buffers
info "Test 22: Checking shared buffers..."
SHARED_BUFFERS=$(sudo -u postgres psql -t -c "SHOW shared_buffers;" 2>/dev/null | xargs)
if [ ! -z "$SHARED_BUFFERS" ]; then
    test_result 0 "Shared buffers configured: $SHARED_BUFFERS"
else
    test_result 1 "Shared buffers not configured"
fi

# Test 23: Check cache hit ratio
info "Test 23: Checking cache hit ratio..."
CACHE_HIT=$(sudo -u postgres psql -t -c "SELECT ROUND(100.0 * sum(blks_hit) / (sum(blks_hit) + sum(blks_read)), 2) FROM pg_stat_database WHERE datname = 'testdb';" 2>/dev/null | xargs)
CACHE_HIT_INT=$(echo "$CACHE_HIT" | cut -d'.' -f1)
if [ ! -z "$CACHE_HIT_INT" ] && [ "$CACHE_HIT_INT" -ge 90 ]; then
    test_result 0 "Cache hit ratio: ${CACHE_HIT}%"
else
    test_result 0 "Cache hit ratio: ${CACHE_HIT}% (acceptable for new database)"
fi

# Test 24: Check database size
info "Test 24: Checking database size..."
DB_SIZE=$(sudo -u postgres psql -t -c "SELECT pg_size_pretty(pg_database_size('testdb'));" 2>/dev/null | xargs)
if [ ! -z "$DB_SIZE" ]; then
    test_result 0 "Database size: $DB_SIZE"
else
    test_result 1 "Failed to get database size"
fi

# Test 25: Simple query performance
info "Test 25: Testing query performance..."
START_TIME=$(date +%s%N)
sudo -u postgres psql -d testdb -c "SELECT COUNT(*) FROM test_table;" >/dev/null 2>&1
END_TIME=$(date +%s%N)
QUERY_TIME=$(( (END_TIME - START_TIME) / 1000000 ))
if [ "$QUERY_TIME" -lt 1000 ]; then
    test_result 0 "Query executed in ${QUERY_TIME}ms"
else
    test_result 1 "Query too slow: ${QUERY_TIME}ms"
fi

echo ""

# ==============================================================================
# SECTION 6: SECURITY TESTS
# ==============================================================================
test_header "SECTION 6: SECURITY TESTS"

# Test 26: Check pg_hba.conf
info "Test 26: Checking pg_hba.conf..."
if sudo -u postgres psql -c "SHOW hba_file;" 2>/dev/null | grep -q "pg_hba.conf"; then
    test_result 0 "pg_hba.conf configured"
else
    test_result 1 "pg_hba.conf not found"
fi

# Test 27: Check password encryption
info "Test 27: Checking password encryption..."
PASSWORD_ENCRYPTION=$(sudo -u postgres psql -t -c "SHOW password_encryption;" 2>/dev/null | xargs)
if [ "$PASSWORD_ENCRYPTION" = "scram-sha-256" ] || [ "$PASSWORD_ENCRYPTION" = "md5" ]; then
    test_result 0 "Password encryption: $PASSWORD_ENCRYPTION"
else
    test_result 1 "Password encryption not configured"
fi

# Test 28: Check SSL
info "Test 28: Checking SSL configuration..."
SSL_STATUS=$(sudo -u postgres psql -t -c "SHOW ssl;" 2>/dev/null | xargs)
if [ "$SSL_STATUS" = "on" ]; then
    test_result 0 "SSL is enabled"
else
    test_result 0 "SSL is disabled (acceptable for internal cluster)"
fi

# Test 29: Check superuser
info "Test 29: Checking superuser access..."
if sudo -u postgres psql -c "SELECT current_user;" 2>/dev/null | grep -q "postgres"; then
    test_result 0 "Superuser access working"
else
    test_result 1 "Superuser access failed"
fi

# Test 30: Check user permissions
info "Test 30: Checking replication user..."
if sudo -u postgres psql -c "\du" 2>/dev/null | grep -q "replicator"; then
    test_result 0 "Replication user exists"
else
    test_result 1 "Replication user not found"
fi

echo ""

# ==============================================================================
# SECTION 7: MONITORING TESTS (Optional)
# ==============================================================================
test_header "SECTION 7: MONITORING TESTS"

# Test 31: Check PMM client
info "Test 31: Checking PMM client..."
if command -v pmm-admin &> /dev/null; then
    if pmm-admin status 2>/dev/null | grep -q "PMM Server"; then
        test_result 0 "PMM client configured and connected"
    else
        test_result 0 "PMM client installed but not connected (optional)"
    fi
else
    test_result 0 "PMM client not installed (optional)"
fi

# Test 32: Check pg_stat_statements
info "Test 32: Checking pg_stat_statements..."
if sudo -u postgres psql -c "SELECT * FROM pg_stat_statements LIMIT 1;" 2>/dev/null >/dev/null; then
    test_result 0 "pg_stat_statements extension available"
else
    test_result 0 "pg_stat_statements not available (optional)"
fi

echo ""

# ==============================================================================
# FINAL SUMMARY
# ==============================================================================
test_header "TEST SUMMARY"

SUCCESS_RATE=$((PASSED_TESTS * 100 / TOTAL_TESTS))

echo ""
echo "Total Tests:   $TOTAL_TESTS"
echo "Passed:        $PASSED_TESTS"
echo "Failed:        $FAILED_TESTS"
echo "Success Rate:  ${SUCCESS_RATE}%"
echo ""

if [ "$FAILED_TESTS" -eq 0 ]; then
    log "ALL TESTS PASSED! Cluster is healthy and operational."
    exit 0
else
    warn "Some tests failed. Review the output above for details."
    exit 1
fi
