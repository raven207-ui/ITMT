#!/usr/bin/env bash
# ITMT Enterprise — IT Maintenance & Troubleshooting Tool
# Platform: Linux (Bash) | Mode: Enterprise

VERSION="1.0"
MODE="Enterprise"
TITLE="IT Maintenance & Troubleshooting Tool"
AUDIT_LOG="$HOME/ITMT_AuditLog_$(date +%Y%m%d_%H%M%S).txt"
SESSION_LOG=()

# ── color codes ───────────────────────────────────────────────────────────────

RED='\033[0;31m'; YELLOW='\033[1;33m'; GREEN='\033[0;32m'
CYAN='\033[0;36m'; WHITE='\033[1;37m'; GRAY='\033[0;37m'; NC='\033[0m'

# ── helpers ───────────────────────────────────────────────────────────────────

show_banner() {
    clear
    echo -e "${CYAN}=============================================${NC}"
    echo -e "${WHITE}  $TITLE${NC}"
    echo -e "${CYAN}  [$MODE v$VERSION]  $(date '+%Y-%m-%d %H:%M:%S')${NC}"
    echo -e "${GRAY}  Host: $(hostname) | User: $(whoami)${NC}"
    echo -e "${CYAN}=============================================${NC}"
    echo ""
}

pause_menu() {
    echo ""
    read -rp "$(echo -e "${GRAY}Press Enter to continue...${NC}")"
}

confirm_action() {
    read -rp "$(echo -e "${YELLOW}CONFIRM: $1 (y/n): ${NC}")" ans
    [[ "$ans" == "y" ]]
}

log_action() {
    local entry="[$(date '+%H:%M:%S')] $1"
    SESSION_LOG+=("$entry")
}

save_audit_log() {
    [[ ${#SESSION_LOG[@]} -eq 0 ]] && return
    {
        echo "ITMT Enterprise Session Audit Log"
        echo "Host   : $(hostname)"
        echo "User   : $(whoami)"
        echo "Date   : $(date '+%Y-%m-%d %H:%M:%S')"
        echo "========================================"
        for entry in "${SESSION_LOG[@]}"; do echo "$entry"; done
    } > "$AUDIT_LOG"
    echo -e "${CYAN}Audit log saved: $AUDIT_LOG${NC}"
}

# ── main menu ─────────────────────────────────────────────────────────────────

show_main_menu() {
    show_banner
    echo -e "  ${GREEN}1. Network Diagnostics${NC}"
    echo -e "  ${GREEN}2. System Health${NC}"
    echo -e "  ${GREEN}3. Services & Processes${NC}"
    echo -e "  ${GREEN}4. Logs & Events${NC}"
    echo -e "  ${YELLOW}5. System Repair${NC}"
    echo -e "  ${RED}0. Exit & Save Audit Log${NC}"
    echo ""
    read -rp "Select option: " choice
    echo "$choice"
}

# ── network diagnostics ───────────────────────────────────────────────────────

show_network_menu() {
    show_banner
    echo -e "  ${CYAN}[Network Diagnostics]${NC}"
    echo ""
    echo -e "  ${GREEN}1. Ping test${NC}"
    echo -e "  ${GREEN}2. Traceroute${NC}"
    echo -e "  ${GREEN}3. DNS lookup${NC}"
    echo -e "  ${GREEN}4. Open port scan (local)${NC}"
    echo -e "  ${GREEN}5. Network interfaces${NC}"
    echo -e "  ${GREEN}6. Active connections${NC}"
    echo -e "  ${GREEN}7. ARP table${NC}"
    echo -e "  ${GRAY}0. Back${NC}"
    echo ""
    read -rp "Select option: " choice
    echo "$choice"
}

net_ping() {
    read -rp "Hostname or IP: " target
    read -rp "Count (default 4): " count
    [[ -z "$count" ]] && count=4
    log_action "PING $target (count=$count)"
    echo ""
    ping -c "$count" "$target"
    pause_menu
}

net_traceroute() {
    read -rp "Hostname or IP: " target
    log_action "TRACEROUTE $target"
    echo ""
    if command -v traceroute &>/dev/null; then traceroute "$target"
    else mtr --report "$target"; fi
    pause_menu
}

net_dns() {
    read -rp "Hostname to resolve: " target
    log_action "DNS LOOKUP $target"
    echo ""
    if command -v dig &>/dev/null; then dig "$target"
    else nslookup "$target"; fi
    pause_menu
}

net_portscan() {
    read -rp "Host (default: localhost): " target
    [[ -z "$target" ]] && target="localhost"
    read -rp "Start port (default 1): " start
    read -rp "End port (default 1024): " end
    [[ -z "$start" ]] && start=1
    [[ -z "$end" ]] && end=1024
    log_action "PORT SCAN $target $start-$end"
    echo ""
    echo -e "${YELLOW}Scanning $target ports $start-$end ...${NC}"
    for ((p=start; p<=end; p++)); do
        (echo >/dev/tcp/"$target"/"$p") 2>/dev/null && echo -e "  ${GREEN}Port $p : OPEN${NC}"
    done
    pause_menu
}

net_interfaces() {
    log_action "VIEW network interfaces"
    echo ""
    if command -v ip &>/dev/null; then ip addr show
    else ifconfig; fi
    pause_menu
}

net_connections() {
    log_action "VIEW active connections"
    echo ""
    if command -v ss &>/dev/null; then ss -tunapw
    else netstat -tunapw; fi
    pause_menu
}

net_arp() {
    log_action "VIEW ARP table"
    echo ""
    arp -n
    pause_menu
}

run_network_menu() {
    while true; do
        c=$(show_network_menu)
        case "$c" in
            1) net_ping ;;        2) net_traceroute ;;
            3) net_dns ;;         4) net_portscan ;;
            5) net_interfaces ;;  6) net_connections ;;
            7) net_arp ;;         0) break ;;
        esac
    done
}

# ── system health ─────────────────────────────────────────────────────────────

show_health_menu() {
    show_banner
    echo -e "  ${CYAN}[System Health]${NC}"
    echo ""
    echo -e "  ${GREEN}1. CPU & RAM usage${NC}"
    echo -e "  ${GREEN}2. Disk space${NC}"
    echo -e "  ${GREEN}3. Top processes (CPU)${NC}"
    echo -e "  ${GREEN}4. Top processes (RAM)${NC}"
    echo -e "  ${GREEN}5. System uptime${NC}"
    echo -e "  ${GREEN}6. Hardware info${NC}"
    echo -e "  ${GRAY}0. Back${NC}"
    echo ""
    read -rp "Select option: " choice
    echo "$choice"
}

health_cpuram() {
    log_action "VIEW CPU/RAM"
    echo ""
    echo -e "${WHITE}=== CPU ===${NC}"
    lscpu | grep -E "Model name|Socket|Core|Thread|MHz"
    echo ""
    echo -e "${WHITE}=== Memory ===${NC}"
    free -h
    pause_menu
}

health_disk() {
    log_action "VIEW disk space"
    echo ""
    df -h | grep -v tmpfs
    pause_menu
}

health_top_cpu() {
    log_action "VIEW top CPU processes"
    echo ""
    echo -e "${YELLOW}Top 20 by CPU:${NC}"
    ps aux --sort=-%cpu | head -21
    pause_menu
}

health_top_ram() {
    log_action "VIEW top RAM processes"
    echo ""
    echo -e "${YELLOW}Top 20 by RAM:${NC}"
    ps aux --sort=-%mem | head -21
    pause_menu
}

health_uptime() {
    log_action "VIEW uptime"
    echo ""
    uptime -p
    echo ""
    who -b
    pause_menu
}

health_hw() {
    log_action "VIEW hardware info"
    echo ""
    if command -v hostnamectl &>/dev/null; then hostnamectl; fi
    echo ""
    if command -v dmidecode &>/dev/null; then
        echo -e "${YELLOW}BIOS:${NC}"
        dmidecode -t bios 2>/dev/null | grep -E "Vendor|Version|Release"
    fi
    pause_menu
}

run_health_menu() {
    while true; do
        c=$(show_health_menu)
        case "$c" in
            1) health_cpuram ;;  2) health_disk ;;
            3) health_top_cpu ;; 4) health_top_ram ;;
            5) health_uptime ;;  6) health_hw ;;
            0) break ;;
        esac
    done
}

# ── services & processes ──────────────────────────────────────────────────────

show_services_menu() {
    show_banner
    echo -e "  ${CYAN}[Services & Processes]${NC}"
    echo ""
    echo -e "  ${GREEN}1. List all services${NC}"
    echo -e "  ${GREEN}2. List running services${NC}"
    echo -e "  ${GREEN}3. List failed services${NC}"
    echo -e "  ${YELLOW}4. Start a service${NC}"
    echo -e "  ${YELLOW}5. Stop a service${NC}"
    echo -e "  ${YELLOW}6. Restart a service${NC}"
    echo -e "  ${RED}7. Kill process by name${NC}"
    echo -e "  ${GREEN}8. Search process by name${NC}"
    echo -e "  ${GRAY}0. Back${NC}"
    echo ""
    read -rp "Select option: " choice
    echo "$choice"
}

svc_list_all()     { log_action "LIST all services";     echo ""; systemctl list-units --type=service | less; pause_menu; }
svc_list_running() { log_action "LIST running services"; echo ""; systemctl list-units --type=service --state=running; pause_menu; }
svc_list_failed()  { log_action "LIST failed services";  echo ""; systemctl list-units --type=service --state=failed; pause_menu; }

svc_start() {
    read -rp "Service name: " n
    if confirm_action "Start '$n'?"; then
        sudo systemctl start "$n" && { log_action "STARTED service: $n"; echo -e "${GREEN}Started: $n${NC}"; } || echo -e "${RED}Failed.${NC}"
    fi
    pause_menu
}

svc_stop() {
    read -rp "Service name: " n
    if confirm_action "Stop '$n'?"; then
        sudo systemctl stop "$n" && { log_action "STOPPED service: $n"; echo -e "${YELLOW}Stopped: $n${NC}"; } || echo -e "${RED}Failed.${NC}"
    fi
    pause_menu
}

svc_restart() {
    read -rp "Service name: " n
    if confirm_action "Restart '$n'?"; then
        sudo systemctl restart "$n" && { log_action "RESTARTED service: $n"; echo -e "${GREEN}Restarted: $n${NC}"; } || echo -e "${RED}Failed.${NC}"
    fi
    pause_menu
}

proc_kill_name() {
    read -rp "Process name: " name
    pids=$(pgrep -x "$name")
    if [[ -z "$pids" ]]; then echo -e "${YELLOW}Not found: $name${NC}"
    else
        echo "$pids" | xargs -I{} ps -p {} -o pid,comm,pcpu,pmem
        if confirm_action "Kill all instances of '$name'?"; then
            pkill -x "$name" && { log_action "KILLED process: $name"; echo -e "${GREEN}Killed.${NC}"; } || echo -e "${RED}Failed.${NC}"
        fi
    fi
    pause_menu
}

proc_search() {
    read -rp "Name (partial): " name
    echo ""
    ps aux | grep -i "$name" | grep -v grep
    pause_menu
}

run_services_menu() {
    while true; do
        c=$(show_services_menu)
        case "$c" in
            1) svc_list_all ;;     2) svc_list_running ;;
            3) svc_list_failed ;;  4) svc_start ;;
            5) svc_stop ;;         6) svc_restart ;;
            7) proc_kill_name ;;   8) proc_search ;;
            0) break ;;
        esac
    done
}

# ── logs & events ─────────────────────────────────────────────────────────────

show_logs_menu() {
    show_banner
    echo -e "  ${CYAN}[Logs & Events]${NC}"
    echo ""
    echo -e "  ${GREEN}1. Last 100 system log lines${NC}"
    echo -e "  ${GREEN}2. Last 50 kernel errors${NC}"
    echo -e "  ${GREEN}3. Failed SSH attempts${NC}"
    echo -e "  ${GREEN}4. Filter by keyword${NC}"
    echo -e "  ${GRAY}0. Back${NC}"
    echo ""
    read -rp "Select option: " choice
    echo "$choice"
}

log_system() {
    log_action "VIEW system log"
    echo ""
    if command -v journalctl &>/dev/null; then journalctl -n 100 --no-pager | less
    else tail -n 100 /var/log/syslog | less; fi
    pause_menu
}

log_kernel_errors() {
    log_action "VIEW kernel errors"
    echo ""
    if command -v journalctl &>/dev/null; then journalctl -k -p err -n 50 --no-pager | less
    else dmesg --level=err | tail -50 | less; fi
    pause_menu
}

log_ssh_failures() {
    log_action "VIEW failed SSH attempts"
    echo ""
    echo -e "${YELLOW}Failed SSH attempts:${NC}"
    if command -v journalctl &>/dev/null; then
        journalctl -u sshd --no-pager | grep -i "failed\|invalid\|error" | tail -50
    else
        grep -i "failed\|invalid" /var/log/auth.log 2>/dev/null | tail -50
    fi
    pause_menu
}

log_filter() {
    read -rp "Keyword: " kw
    log_action "SEARCH logs for '$kw'"
    echo ""
    if command -v journalctl &>/dev/null; then journalctl --no-pager | grep -i "$kw" | tail -100 | less
    else grep -i "$kw" /var/log/syslog | tail -100 | less; fi
    pause_menu
}

run_logs_menu() {
    while true; do
        c=$(show_logs_menu)
        case "$c" in
            1) log_system ;;          2) log_kernel_errors ;;
            3) log_ssh_failures ;;    4) log_filter ;;
            0) break ;;
        esac
    done
}

# ── system repair ─────────────────────────────────────────────────────────────

show_repair_menu() {
    show_banner
    echo -e "  ${CYAN}[System Repair]${NC}"
    echo -e "  ${RED}Most operations require sudo${NC}"
    echo ""
    echo -e "  ${GREEN}1. Check filesystem (read-only, fsck -n)${NC}"
    echo -e "  ${YELLOW}2. Package manager integrity${NC}"
    echo -e "  ${YELLOW}3. Fix broken packages (apt --fix-broken)${NC}"
    echo -e "  ${YELLOW}4. Reinstall a package${NC}"
    echo -e "  ${RED}5. Force fsck on next reboot${NC}"
    echo -e "  ${GRAY}0. Back${NC}"
    echo ""
    read -rp "Select option: " choice
    echo "$choice"
}

repair_fsck_check() {
    read -rp "Device (e.g. /dev/sda1): " dev
    log_action "FSCK check (read-only) $dev"
    echo ""
    sudo fsck -n "$dev"
    pause_menu
}

repair_pkg_integrity() {
    log_action "CHECK package integrity"
    echo ""
    if command -v apt &>/dev/null; then sudo apt-get check; sudo dpkg --audit
    elif command -v dnf &>/dev/null; then sudo dnf check
    else echo -e "${YELLOW}No supported package manager found.${NC}"; fi
    pause_menu
}

repair_fix_broken() {
    if command -v apt &>/dev/null; then
        if confirm_action "Run apt --fix-broken install?"; then
            log_action "RAN apt --fix-broken"
            sudo apt --fix-broken install
        fi
    else echo -e "${YELLOW}Only supported on Debian/Ubuntu.${NC}"; fi
    pause_menu
}

repair_reinstall() {
    read -rp "Package name: " pkg
    if confirm_action "Reinstall '$pkg'?"; then
        log_action "REINSTALLED package: $pkg"
        if command -v apt &>/dev/null; then sudo apt install --reinstall "$pkg"
        elif command -v dnf &>/dev/null; then sudo dnf reinstall "$pkg"; fi
    fi
    pause_menu
}

repair_force_fsck() {
    if confirm_action "Force fsck on NEXT reboot?"; then
        sudo touch /forcefsck
        log_action "CREATED /forcefsck"
        echo -e "${GREEN}Done. Triggers on next boot.${NC}"
    fi
    pause_menu
}

run_repair_menu() {
    while true; do
        c=$(show_repair_menu)
        case "$c" in
            1) repair_fsck_check ;;      2) repair_pkg_integrity ;;
            3) repair_fix_broken ;;      4) repair_reinstall ;;
            5) repair_force_fsck ;;      0) break ;;
        esac
    done
}

# ── main loop ─────────────────────────────────────────────────────────────────

echo -e "${GRAY}Session audit log will be saved on exit.${NC}"
log_action "SESSION STARTED on $(hostname) by $(whoami)"

while true; do
    choice=$(show_main_menu)
    case "$choice" in
        1) run_network_menu ;;   2) run_health_menu ;;
        3) run_services_menu ;;  4) run_logs_menu ;;
        5) run_repair_menu ;;
        0)
            log_action "SESSION ENDED"
            save_audit_log
            echo -e "\n${CYAN}Goodbye.${NC}"
            exit 0
            ;;
    esac
done
