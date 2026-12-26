
#!/bin/bash

# ==========================================
# Linux Server Health Monitor
# Author: Your GitHub Username
# Purpose: Automated Linux Server Health Check
# ==========================================

set -u

# Load configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="$SCRIPT_DIR/config.env"

if [[ -f "$CONFIG_FILE" ]]; then
    source "$CONFIG_FILE"
fi

CPU_THRESHOLD="${CPU_THRESHOLD:-80}"
MEMORY_THRESHOLD="${MEMORY_THRESHOLD:-80}"
DISK_THRESHOLD="${DISK_THRESHOLD:-85}"

LOG_DIR="$SCRIPT_DIR/logs"
mkdir -p "$LOG_DIR"

LOG_FILE="$LOG_DIR/health_$(date +%F).log"

HOSTNAME=$(hostname)
DATE=$(date '+%Y-%m-%d %H:%M:%S')

PASS=0
WARN=0
FAIL=0

# Logging function
log() {
    echo "[$(date '+%H:%M:%S')] $1" | tee -a "$LOG_FILE"
}

# Status evaluation
check_status() {
    local name="$1"
    local value="$2"
    local threshold="$3"

    if (( value >= threshold )); then
        log "WARNING: $name usage is ${value}%"
        ((WARN+=1))
    else
        log "OK: $name usage is ${value}%"
        ((PASS+=1))
    fi
}

# CPU utilization
check_cpu() {
    local cpu1 idle1 total1
    local cpu2 idle2 total2

    read -r _ u n s i iw irq sirq st rest < /proc/stat
    idle1=$((i + iw))
    total1=$((u + n + s + i + iw + irq + sirq + st))

    sleep 1

    read -r _ u n s i iw irq sirq st rest < /proc/stat
    idle2=$((i + iw))
    total2=$((u + n + s + i + iw + irq + sirq + st))

    local total_diff=$((total2 - total1))
    local idle_diff=$((idle2 - idle1))

    if (( total_diff > 0 )); then
        CPU_USAGE=$(( (100 * (total_diff - idle_diff)) / total_diff ))
    else
        CPU_USAGE=0
    fi

    check_status "CPU" "$CPU_USAGE" "$CPU_THRESHOLD"
}

# Memory utilization
check_memory() {
    local total available

    total=$(awk '/MemTotal/ {print $2}' /proc/meminfo)
    available=$(awk '/MemAvailable/ {print $2}' /proc/meminfo)

    local used=$((total - available))
    local usage=$((used * 100 / total))

    check_status "Memory" "$usage" "$MEMORY_THRESHOLD"
}

# Disk utilization
check_disk() {
    local usage

    usage=$(df -P / | awk 'NR==2 {gsub("%","",$5); print $5}')

    check_status "Root Disk" "$usage" "$DISK_THRESHOLD"
}

# Load average
check_load() {
    local load

    load=$(awk '{print $1}' /proc/loadavg)

    log "INFO: 1-minute Load Average: $load"
}

# Service health
check_service() {
    local service="$1"

    if systemctl is-active --quiet "$service"; then
        log "OK: $service service is running"
        ((PASS+=1))
    else
        log "CRITICAL: $service service is not running"
        ((FAIL+=1))
    fi
}

# Network connectivity
check_network() {
    if curl -fsS --max-time 5 \
        "${HEALTH_URL:-https://www.google.com}" \
        -o /dev/null; then
        log "OK: Network connectivity is available"
        ((PASS+=1))
    else
        log "WARNING: Network connectivity check failed"
        ((WARN+=1))
    fi
}

# Uptime
check_uptime() {
    local uptime_info
    uptime_info=$(uptime -p 2>/dev/null || uptime)

    log "INFO: Server Uptime: $uptime_info"
}

# Main execution
log "========================================"
log "SERVER HEALTH CHECK STARTED"
log "Hostname: $HOSTNAME"
log "Date: $DATE"
log "========================================"

check_cpu
check_memory
check_disk
check_load
check_uptime

for service in ${SERVICES:-}; do
    check_service "$service"
done

check_network

log "========================================"
log "HEALTH CHECK SUMMARY"
log "PASS: $PASS | WARNING: $WARN | CRITICAL: $FAIL"
log "========================================"

if (( FAIL > 0 )); then
    exit 2
elif (( WARN > 0 )); then
    exit 1
else
    exit 0
fi

