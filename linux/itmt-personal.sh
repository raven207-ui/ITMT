#!/usr/bin/env bash
# ITMT Personal — IT Maintenance & Troubleshooting Tool
# Platform: Linux (Bash) | Mode: Personal

VERSION="1.0"
MODE="Personal"
TITLE="IT Maintenance & Troubleshooting Tool"

# ── color codes ───────────────────────────────────────────────────────────────

RED='\033[0;31m'; YELLOW='\033[1;33m'; GREEN='\033[0;32m'
CYAN='\033[0;36m'; WHITE='\033[1;37m'; GRAY='\033[0;37m'; NC='\033[0m'

# ── helpers ───────────────────────────────────────────────────────────────────

show_banner() {
    clear
    echo -e "${CYAN}=============================================${NC}"
    echo -e "${WHITE}  $TITLE${NC}"
    echo -e "${YELLOW}  [$MODE v$VERSION]  $(date '+%Y-%m-%d %H:%M:%S')${NC}"
    echo -e "${CYAN}=============================================${NC}"
    echo ""
}

pause_menu() {
    echo ""
    read -rp "$(echo -e "${GRAY}Press Enter to continue...${NC}")"
}

confirm_action() {
    read -rp "$(echo -e "${YELLOW}$1 (y/n): ${NC}")" ans
    [[ "$ans" == "y" ]]
}

require_cmd() {
    if ! command -v "$1" &>/dev/null; then
        echo -e "${YELLOW}$1 not found. Install it and retry.${NC}"
        pause_menu
        return 1
    fi
    return 0
}

# ── main menu ─────────────────────────────────────────────────────────────────

show_main_menu() {
    show_banner
    echo -e "  ${GREEN}1. Network Diagnostics${NC}"
    echo -e "  ${GREEN}2. System Health${NC}"
    echo -e "  ${GREEN}3. Services & Processes${NC}"
    echo -e "  ${GREEN}4. Logs & Events${NC}"
    echo -e "  ${YELLOW}5. System Repair (fsck / pkg health)${NC}"
    echo -e "  ${YELLOW}6. Disk Cleanup & Temp Files${NC}"
    echo -e "  ${RED}0. Exit${NC}"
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
    echo -e "  ${YELLOW}8. Firewall rules (iptables/ufw)${NC}"
    echo -e "  ${YELLOW}9. Speed test (speedtest-cli)${NC}"
    echo -e "  ${GRAY}0. Back${NC}"
    echo ""
    read -rp "Select option: " choice
    echo "$choice"
}

net_ping() {
    read -rp "Hostname or IP: " target
    read -rp "Count (default 4): " count
    [[ -z "$count" ]] && count=4
    echo ""
    ping -c "$count" "$target"
    pause_menu
}

net_traceroute() {
    read -rp "Hostname or IP: " target
    echo ""
    if command -v traceroute &>/dev/null; then traceroute "$target"
    else mtr --report "$target"; fi
    pause_menu
}

net_dns() {
    read -rp "Hostname to resolve: " target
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
    echo ""
    echo -e "${YELLOW}Scanning $target ports $start-$end ...${NC}"
    for ((p=start; p<=end; p++)); do
        (echo >/dev/tcp/"$target"/"$p") 2>/dev/null && echo -e "  ${GREEN}Port $p : OPEN${NC}"
    done
    pause_menu
}

net_interfaces() {
    echo ""
    if command -v ip &>/dev/null; then ip addr show
    else ifconfig; fi
    pause_menu
}

net_connections() {
    echo ""
    if command -v ss &>/dev/null; then ss -tunapw
    else netstat -tunapw; fi
    pause_menu
}

net_arp() {
    echo ""
    arp -n
    pause_menu
}

net_firewall() {
    echo ""
    if command -v ufw &>/dev/null; then
        echo -e "${YELLOW}UFW Status:${NC}"
        ufw status verbose
    elif command -v iptables &>/dev/null; then
        echo -e "${YELLOW}iptables rules:${NC}"
        iptables -L -n -v
    else
        echo -e "${YELLOW}No firewall tool found (ufw/iptables).${NC}"
    fi
    pause_menu
}

net_speedtest() {
    require_cmd speedtest-cli || return
    speedtest-cli
    pause_menu
}

run_network_menu() {
    while true; do
        c=$(show_network_menu)
        case "$c" in
            1) net_ping ;;        2) net_traceroute ;;
            3) net_dns ;;         4) net_portscan ;;
            5) net_interfaces ;;  6) net_connections ;;
            7) net_arp ;;         8) net_firewall ;;
            9) net_speedtest ;;   0) break ;;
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
    echo -e "  ${YELLOW}7. CPU temperature (sensors)${NC}"
    echo -e "  ${YELLOW}8. Startup services${NC}"
    echo -e "  ${GRAY}0. Back${NC}"
    echo ""
    read -rp "Select option: " choice
    echo "$choice"
}

health_cpuram() {
    echo ""
    echo -e "${WHITE}=== CPU ===${NC}"
    lscpu | grep -E "Model name|Socket|Core|Thread|MHz"
    echo ""
    echo -e "${WHITE}=== Memory ===${NC}"
    free -h
    pause_menu
}

health_disk() {
    echo ""
    df -h | grep -v tmpfs
    pause_menu
}

health_top_cpu() {
    echo ""
    echo -e "${YELLOW}Top 20 by CPU:${NC}"
    ps aux --sort=-%cpu | head -21
    pause_menu
}

health_top_ram() {
    echo ""
    echo -e "${YELLOW}Top 20 by RAM:${NC}"
    ps aux --sort=-%mem | head -21
    pause_menu
}

health_uptime() {
    echo ""
    uptime -p
    echo ""
    who -b
    pause_menu
}

health_hw() {
    echo ""
    if command -v hostnamectl &>/dev/null; then hostnamectl; fi
    echo ""
    if command -v dmidecode &>/dev/null; then
        echo -e "${YELLOW}BIOS:${NC}"
        dmidecode -t bios 2>/dev/null | grep -E "Vendor|Version|Release"
    fi
    pause_menu
}

health_temp() {
    echo ""
    if command -v sensors &>/dev/null; then sensors
    else echo -e "${YELLOW}lm-sensors not installed. Run: sudo apt install lm-sensors${NC}"; fi
    pause_menu
}

health_startup() {
    echo ""
    if command -v systemctl &>/dev/null; then
        systemctl list-unit-files --type=service --state=enabled | less
    else
        echo -e "${YELLOW}systemctl not available.${NC}"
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
            7) health_temp ;;    8) health_startup ;;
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
    echo -e "  ${RED}8. Kill process by PID${NC}"
    echo -e "  ${GREEN}9. Search process by name${NC}"
    echo -e "  ${GRAY}0. Back${NC}"
    echo ""
    read -rp "Select option: " choice
    echo "$choice"
}

svc_list_all()     { echo ""; systemctl list-units --type=service | less; pause_menu; }
svc_list_running() { echo ""; systemctl list-units --type=service --state=running; pause_menu; }
svc_list_failed()  { echo ""; systemctl list-units --type=service --state=failed; pause_menu; }

svc_start() {
    read -rp "Service name: " n
    if confirm_action "Start '$n'?"; then
        sudo systemctl start "$n" && echo -e "${GREEN}Started: $n${NC}" || echo -e "${RED}Failed.${NC}"
    fi
    pause_menu
}

svc_stop() {
    read -rp "Service name: " n
    if confirm_action "Stop '$n'?"; then
        sudo systemctl stop "$n" && echo -e "${YELLOW}Stopped: $n${NC}" || echo -e "${RED}Failed.${NC}"
    fi
    pause_menu
}

svc_restart() {
    read -rp "Service name: " n
    if confirm_action "Restart '$n'?"; then
        sudo systemctl restart "$n" && echo -e "${GREEN}Restarted: $n${NC}" || echo -e "${RED}Failed.${NC}"
    fi
    pause_menu
}

proc_kill_name() {
    read -rp "Process name: " name
    pids=$(pgrep -x "$name")
    if [[ -z "$pids" ]]; then echo -e "${YELLOW}Not found: $name${NC}"
    else
        echo "$pids" | xargs -I{} ps -p {} -o pid,comm,pcpu,pmem
        if confirm_action "Kill all?"; then
            pkill -x "$name" && echo -e "${GREEN}Killed.${NC}" || echo -e "${RED}Failed.${NC}"
        fi
    fi
    pause_menu
}

proc_kill_pid() {
    read -rp "PID: " pid
    if ps -p "$pid" &>/dev/null; then
        ps -p "$pid" -o pid,comm,pcpu,pmem
        if confirm_action "Kill PID $pid?"; then
            kill -9 "$pid" && echo -e "${GREEN}Killed.${NC}" || echo -e "${RED}Failed.${NC}"
        fi
    else echo -e "${YELLOW}PID $pid not found.${NC}"; fi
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
            1) svc_list_all ;;    2) svc_list_running ;;
            3) svc_list_failed ;; 4) svc_start ;;
            5) svc_stop ;;        6) svc_restart ;;
            7) proc_kill_name ;;  8) proc_kill_pid ;;
            9) proc_search ;;     0) break ;;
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
    echo -e "  ${GREEN}4. Filter journalctl by keyword${NC}"
    echo -e "  ${YELLOW}5. Export logs to file${NC}"
    echo -e "  ${GRAY}0. Back${NC}"
    echo ""
    read -rp "Select option: " choice
    echo "$choice"
}

log_system() {
    echo ""
    if command -v journalctl &>/dev/null; then journalctl -n 100 --no-pager | less
    else tail -n 100 /var/log/syslog | less; fi
    pause_menu
}

log_kernel_errors() {
    echo ""
    if command -v journalctl &>/dev/null; then journalctl -k -p err -n 50 --no-pager | less
    else dmesg --level=err | tail -50 | less; fi
    pause_menu
}

log_ssh_failures() {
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
    echo ""
    if command -v journalctl &>/dev/null; then journalctl --no-pager | grep -i "$kw" | tail -100 | less
    else grep -i "$kw" /var/log/syslog | tail -100 | less; fi
    pause_menu
}

log_export() {
    path="$HOME/itmt_logs_$(date +%Y%m%d_%H%M%S).txt"
    if command -v journalctl &>/dev/null; then journalctl -n 500 --no-pager > "$path"
    else tail -500 /var/log/syslog > "$path"; fi
    echo -e "${GREEN}Exported to: $path${NC}"
    pause_menu
}

run_logs_menu() {
    while true; do
        c=$(show_logs_menu)
        case "$c" in
            1) log_system ;;         2) log_kernel_errors ;;
            3) log_ssh_failures ;;   4) log_filter ;;
            5) log_export ;;         0) break ;;
        esac
    done
}

# ── system repair ─────────────────────────────────────────────────────────────

show_repair_menu() {
    show_banner
    echo -e "  ${CYAN}[System Repair]${NC}"
    echo -e "  ${RED}Many operations require sudo${NC}"
    echo ""
    echo -e "  ${GREEN}1. Check filesystem (read-only, fsck -n)${NC}"
    echo -e "  ${YELLOW}2. Package manager integrity (apt/dnf)${NC}"
    echo -e "  ${YELLOW}3. Fix broken packages (apt --fix-broken)${NC}"
    echo -e "  ${YELLOW}4. Reinstall package${NC}"
    echo -e "  ${RED}5. Force fsck on next reboot${NC}"
    echo -e "  ${GRAY}0. Back${NC}"
    echo ""
    read -rp "Select option: " choice
    echo "$choice"
}

repair_fsck_check() {
    echo ""
    read -rp "Device (e.g. /dev/sda1): " dev
    echo -e "${YELLOW}Running fsck -n (read-only check) on $dev ...${NC}"
    sudo fsck -n "$dev"
    pause_menu
}

repair_pkg_integrity() {
    echo ""
    if command -v apt &>/dev/null; then
        echo -e "${YELLOW}APT:${NC}"
        sudo apt-get check
        sudo dpkg --audit
    elif command -v dnf &>/dev/null; then
        echo -e "${YELLOW}DNF:${NC}"
        sudo dnf check
    else
        echo -e "${YELLOW}No supported package manager found.${NC}"
    fi
    pause_menu
}

repair_fix_broken() {
    echo ""
    if command -v apt &>/dev/null; then
        if confirm_action "Run apt --fix-broken install?"; then
            sudo apt --fix-broken install
        fi
    else
        echo -e "${YELLOW}Only supported on Debian/Ubuntu.${NC}"
    fi
    pause_menu
}

repair_reinstall() {
    read -rp "Package name: " pkg
    if confirm_action "Reinstall '$pkg'?"; then
        if command -v apt &>/dev/null; then sudo apt install --reinstall "$pkg"
        elif command -v dnf &>/dev/null; then sudo dnf reinstall "$pkg"; fi
    fi
    pause_menu
}

repair_force_fsck() {
    echo ""
    if confirm_action "Force fsck on NEXT reboot?"; then
        sudo touch /forcefsck
        echo -e "${GREEN}Done. /forcefsck created — will trigger on next boot.${NC}"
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

# ── disk cleanup (personal only) ─────────────────────────────────────────────

show_cleanup_menu() {
    show_banner
    echo -e "  ${CYAN}[Disk Cleanup & Temp Files]${NC}"
    echo -e "  ${RED}Deleted files are NOT recoverable${NC}"
    echo ""
    echo -e "  ${GREEN}1. Show temp folder sizes${NC}"
    echo -e "  ${YELLOW}2. Clear /tmp${NC}"
    echo -e "  ${YELLOW}3. Clear user ~/.cache${NC}"
    echo -e "  ${YELLOW}4. Clear apt cache${NC}"
    echo -e "  ${YELLOW}5. Remove old kernels (apt autoremove)${NC}"
    echo -e "  ${GRAY}0. Back${NC}"
    echo ""
    read -rp "Select option: " choice
    echo "$choice"
}

cleanup_show_sizes() {
    echo ""
    echo -e "${WHITE}/tmp         : $(du -sh /tmp 2>/dev/null | cut -f1)${NC}"
    echo -e "${WHITE}~/.cache     : $(du -sh ~/.cache 2>/dev/null | cut -f1)${NC}"
    echo -e "${WHITE}/var/cache   : $(du -sh /var/cache 2>/dev/null | cut -f1)${NC}"
    pause_menu
}

cleanup_tmp() {
    if confirm_action "Delete all files in /tmp?"; then
        sudo rm -rf /tmp/* 2>/dev/null
        echo -e "${GREEN}Done.${NC}"
    fi
    pause_menu
}

cleanup_user_cache() {
    if confirm_action "Delete ~/.cache?"; then
        rm -rf ~/.cache/*
        echo -e "${GREEN}Done.${NC}"
    fi
    pause_menu
}

cleanup_apt_cache() {
    if command -v apt &>/dev/null; then
        if confirm_action "Run apt clean?"; then
            sudo apt clean && echo -e "${GREEN}Done.${NC}"
        fi
    else echo -e "${YELLOW}apt not available.${NC}"; fi
    pause_menu
}

cleanup_old_kernels() {
    if command -v apt &>/dev/null; then
        if confirm_action "Run apt autoremove?"; then
            sudo apt autoremove && echo -e "${GREEN}Done.${NC}"
        fi
    else echo -e "${YELLOW}apt not available.${NC}"; fi
    pause_menu
}

run_cleanup_menu() {
    while true; do
        c=$(show_cleanup_menu)
        case "$c" in
            1) cleanup_show_sizes ;;  2) cleanup_tmp ;;
            3) cleanup_user_cache ;;  4) cleanup_apt_cache ;;
            5) cleanup_old_kernels ;; 0) break ;;
        esac
    done
}

# ── main loop ─────────────────────────────────────────────────────────────────

while true; do
    choice=$(show_main_menu)
    case "$choice" in
        1) run_network_menu ;;   2) run_health_menu ;;
        3) run_services_menu ;;  4) run_logs_menu ;;
        5) run_repair_menu ;;    6) run_cleanup_menu ;;
        0) echo -e "\n${CYAN}Goodbye.${NC}"; exit 0 ;;
    esac
done
