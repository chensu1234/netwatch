#!/bin/bash
#
# netwatch - 网络诊断仪表板
# 集成了 ping / traceroute / DNS 查询 / 端口检测
# 作者: Chen Su
# 许可证: MIT
#

set -euo pipefail

# ============================================================
# 工具路径检测 (兼容 macOS 和 Linux)
# ============================================================
PING_CMD="${PING:-$(command -v ping 2>/dev/null || command -v /sbin/ping 2>/dev/null || echo "ping")}"
DIG_CMD="${DIG:-$(command -v dig 2>/dev/null || echo "dig")}"
TRACEROUTE_CMD="${TRACEROUTE:-$(command -v traceroute 2>/dev/null || command -v /usr/sbin/traceroute 2>/dev/null || echo "traceroute")}"
NC_CMD="${NC:-$(command -v nc 2>/dev/null || echo "nc")}"
CURL_CMD="${CURL:-$(command -v curl 2>/dev/null || echo "curl")}"
JQ_CMD="${JQ:-$(command -v jq 2>/dev/null || echo "jq")}"

# ============================================================
# 颜色定义
# ============================================================
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
MAGENTA='\033[0;35m'
CYAN='\033[0;36m'
BOLD='\033[1m'
DIM='\033[2m'
NC='\033[0m'

# ============================================================
# 默认配置
# ============================================================
CONFIG_FILE="${CONFIG_FILE:-./config/targets.conf}"
LOG_DIR="${LOG_DIR:-./log}"
LOG_FILE="${LOG_FILE:-${LOG_DIR}/netwatch.log}"
REPORT_FILE="${REPORT_FILE:-${LOG_DIR}/report.json}"
INTERVAL="${INTERVAL:-5}"
TIMEOUT="${TIMEOUT:-5}"
COUNT=4
MODE="${MODE:-ping}"      # ping | traceroute | dns | port | all
TARGET="${TARGET:-}"
TARGET_PORT="${TARGET_PORT:-80}"
WEBHOOK="${WEBHOOK:-}"
HISTORY_LIMIT=60          # 内存中保留的历史记录条数

# ============================================================
# 全局状态
# ============================================================
declare -a PING_HISTORY=()
declare -a LATENCY_HISTORY=()
PACKET_LOSS=0
LAST_STATUS="unknown"

# ============================================================
# 帮助信息
# ============================================================
show_help() {
    cat << EOF
${BOLD}netwatch${NC} - 网络诊断仪表板

${BOLD}用法:${NC}
    $(basename "$0") [选项]

${BOLD}选项:${NC}
    -m, --mode MODE      诊断模式: ping | traceroute | dns | port | all (默认: ping)
    -t, --target HOST    目标主机 (IP 或域名)
    -p, --port PORT      端口号 (用于 port 模式, 默认: 80)
    -c, --count N         ping 包数量 (默认: 4)
    -i, --interval SEC   ping 间隔秒数 (默认: 5)
    -T, --timeout SEC     超时秒数 (默认: 5)
    -w, --webhook URL     异常告警 Webhook URL
    -C, --config FILE     配置文件路径 (默认: ./config/targets.conf)
    -o, --output FILE     JSON 报告输出路径 (默认: ./log/report.json)
    -r, --report          生成 JSON 报告并退出
    -h, --help            显示帮助信息
    -v, --version         显示版本信息

${BOLD}示例:${NC}
    $(basename "$0") -m ping -t google.com
    $(basename "$0") -m traceroute -t 8.8.8.8
    $(basename "$0") -m dns -t google.com
    $(basename "$0") -m port -t example.com -p 443
    $(basename "$0") -m all -t example.com -w https://hooks.slack.com/xxx

${BOLD}配置文件格式 (config/targets.conf):${NC}
    # 每行一个目标, 格式: host[:port][#label]
    google.com
    8.8.8.8#google-dns
    github.com:443#github-https

EOF
}

show_version() {
    echo "netwatch v1.0.0"
    echo "网络诊断仪表板 - Chen Su"
}

# ============================================================
# 日志函数
# ============================================================
log() {
    local level="$1"
    shift
    local msg="[$(date '+%Y-%m-%d %H:%M:%S')] [${level}] $*"
    echo -e "$msg" >> "$LOG_FILE"
    echo -e "$msg"
}

# 带颜色的终端输出
log_ok()   { echo -e "${GREEN}✔ $*${NC}"; }
log_fail() { echo -e "${RED}✘ $*${NC}"; }
log_warn() { echo -e "${YELLOW}⚠ $*${NC}"; }
log_info() { echo -e "${BLUE}ℹ $*${NC}"; }
log_diy()   { echo -e "${MAGENTA}◆ $*${NC}"; }

# ============================================================
# 解析命令行参数
# ============================================================
parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -m|--mode)      MODE="$2"; shift 2 ;;
            -t|--target)    TARGET="$2"; shift 2 ;;
            -p|--port)      TARGET_PORT="$2"; shift 2 ;;
            -c|--count)     COUNT="$2"; shift 2 ;;
            -i|--interval)  INTERVAL="$2"; shift 2 ;;
            -T|--timeout)   TIMEOUT="$2"; shift 2 ;;
            -w|--webhook)   WEBHOOK="$2"; shift 2 ;;
            -C|--config)    CONFIG_FILE="$2"; shift 2 ;;
            -o|--output)    REPORT_FILE="$2"; shift 2 ;;
            -r|--report)    REPORT_MODE=1; shift ;;
            -h|--help)      show_help; exit 0 ;;
            -v|--version)   show_version; exit 0 ;;
            *)              echo "未知选项: $1"; show_help; exit 1 ;;
        esac
    done
}

# ============================================================
# 初始化目录和文件
# ============================================================
init() {
    mkdir -p "$LOG_DIR"
    touch "$LOG_FILE"
}

# ============================================================
# Ping 检测
# ============================================================
do_ping() {
    local host="$1"
    local result

    log_diy "正在 Ping ${host}..."

    # 兼容 Linux 和 macOS 的 ping 输出格式
    result=$("$PING_CMD" -c "$COUNT" -W "$TIMEOUT" "$host" 2>&1) || true

    if echo "$result" | grep -q "bytes from"; then
        local loss
        loss=$(echo "$result" | grep "packet loss" | grep -oE "[0-9]+%" || echo "0%")
        local avg_rtt
        avg_rtt=$(echo "$result" | grep "rtt" | grep -oE "[0-9.]+/[0-9.]+" | cut -d'/' -f2 || echo "0")
        local min_rtt max_rtt
        min_rtt=$(echo "$result" | grep "rtt" | grep -oE "[0-9.]+/[0-9.]+" | cut -d'/' -f1 || echo "0")
        max_rtt=$(echo "$result" | grep "rtt" | grep -oE "[0-9.]+/[0-9.]+" | cut -d'/' -f3 || echo "0")

        echo "$result" | while IFS= read -r line; do
            [[ "$line" =~ from ]] && echo -e "  ${GREEN}$line${NC}"
        done

        log_info "丢包率: $loss | 平均延迟: ${avg_rtt}ms | 范围: ${min_rtt}-${max_rtt}ms"

        # 发送告警
        if [[ "$loss" != "0%" ]]; then
            PACKET_LOSS="${loss%\%}"
            send_alert "ping" "$host" "Packet loss: $loss"
        fi

        # 记录历史
        PING_HISTORY+=("$(date '+%H:%M:%S'): loss=$loss rtt=${avg_rtt}ms")
        [[ ${#PING_HISTORY[@]} -gt $HISTORY_LIMIT ]] && PING_HISTORY=("${PING_HISTORY[@]: -$HISTORY_LIMIT}")

        return 0
    else
        log_fail "Ping 失败: $host"
        log "ERROR" "Ping failed: $host - $result"
        send_alert "ping" "$host" "Host unreachable"
        return 1
    fi
}

# ============================================================
# Traceroute 检测
# ============================================================
do_traceroute() {
    local host="$1"
    log_diy "正在 traceroute 到 ${host}..."

    local result
    result=$("$TRACEROUTE_CMD" -m 30 -w "$TIMEOUT" "$host" 2>&1) || true

    if echo "$result" | grep -q "\* \* \*"; then
        # 有一些 hops 没有响应
        echo "$result" | head -20 | while IFS= read -r line; do
            if echo "$line" | grep -q "\* \* \*" || echo "$line" | grep -q "^[0-9]"; then
                echo -e "  ${DIM}$line${NC}"
            fi
        done
        log_warn "Traceroute 存在超时 hop"
    else
        echo "$result" | head -20 | while IFS= read -r line; do
            if echo "$line" | grep -qE "^[0-9]+\s" || echo "$line" | grep -q "\* \* \*"; then
                echo -e "  ${CYAN}$line${NC}"
            fi
        done
        log_info "Traceroute 完成"
    fi

    log "INFO" "traceroute to $host: completed"
}

# ============================================================
# DNS 查询
# ============================================================
do_dns() {
    local host="$1"
    log_diy "正在查询 DNS: ${host}..."

    local query_time_start query_time_end

    # A 记录
    local a_result a_time
    query_time_start=$(date +%s%N)
    a_result=$("$DIG_CMD" +short +time="$TIMEOUT" +tries=2 "$host" A 2>&1) || true
    query_time_end=$(date +%s%N)
    a_time=$(( (query_time_end - query_time_start) / 1000000 ))
    [[ -n "$a_result" ]] && echo -e "  ${GREEN}A:${NC} $a_result (${a_time}ms)" || echo -e "  ${RED}A:${NC} 查询失败"

    # AAAA 记录
    local aaaa_result aaaa_time
    query_time_start=$(date +%s%N)
    aaaa_result=$($DIG_CMD +short +time="$TIMEOUT" +tries=2 "$host" AAAA 2>&1) || true
    query_time_end=$(date +%s%N)
    aaaa_time=$(( (query_time_end - query_time_start) / 1000000 ))
    [[ -n "$aaaa_result" ]] && echo -e "  ${GREEN}AAAA:${NC} $aaaa_result (${aaaa_time}ms)" || echo -e "  ${YELLOW}AAAA:${NC} 无 AAAA 记录"

    # MX 记录
    local mx_result
    mx_result=$($DIG_CMD +short +time="$TIMEOUT" +tries=2 "$host" MX 2>&1) || true
    [[ -n "$mx_result" ]] && echo -e "  ${GREEN}MX:${NC} $mx_result"

    # NS 记录
    local ns_result
    ns_result=$($DIG_CMD +short +time="$TIMEOUT" +tries=2 "$host" NS 2>&1) || true
    [[ -n "$ns_result" ]] && echo -e "  ${GREEN}NS:${NC} $ns_result"

    # TXT 记录
    local txt_result
    txt_result=$($DIG_CMD +short +time="$TIMEOUT" +tries=2 "$host" TXT 2>&1) || true
    [[ -n "$txt_result" ]] && echo -e "  ${GREEN}TXT:${NC} $txt_result"

    # CNAME 记录
    local cname_result
    cname_result=$($DIG_CMD +short +time="$TIMEOUT" +tries=2 "$host" CNAME 2>&1) || true
    [[ -n "$cname_result" ]] && echo -e "  ${GREEN}CNAME:${NC} $cname_result"

    # DNS 响应时间告警 (如果超过阈值)
    if [[ $a_time -gt 2000 ]]; then
        send_alert "dns" "$host" "DNS query slow: ${a_time}ms"
    fi

    log "INFO" "DNS query for $host: A=${a_time}ms"
}

# ============================================================
# 端口检测
# ============================================================
do_port_check() {
    local host="$1"
    local port="$2"
    log_diy "正在检测端口: ${host}:${port}..."

    local start_time end_time elapsed
    start_time=$(date +%s%N)

    # 使用 bash 内建 /dev/tcp (需开启) 或 nc
    if timeout "$TIMEOUT" bash -c "echo >/dev/tcp/$host/$port" 2>/dev/null; then
        end_time=$(date +%s%N)
        elapsed=$(( (end_time - start_time) / 1000000 ))
        log_ok "端口开放: ${host}:${port} (${elapsed}ms)"
        LAST_STATUS="open"
        return 0
    else
        # 尝试 nc
        if timeout "$TIMEOUT" "$NC_CMD" -z "$host" "$port" 2>/dev/null; then
            end_time=$(date +%s%N)
            elapsed=$(( (end_time - start_time) / 1000000 ))
            log_ok "端口开放: ${host}:${port} (${elapsed}ms)"
            LAST_STATUS="open"
            return 0
        else
            log_fail "端口关闭或被过滤: ${host}:${port}"
            LAST_STATUS="closed"
            send_alert "port" "${host}:${port}" "Port is closed"
            return 1
        fi
    fi
}

# ============================================================
# HTTP 探测 (HEAD 请求)
# ============================================================
do_http_check() {
    local url="$1"
    log_diy "正在检测 HTTP: ${url}..."

    local http_code response_time
    local start_time end_time
    start_time=$(date +%s%N)

    # 发送 HEAD 请求
    local curl_output
    http_code=$("$CURL_CMD" -s -o /dev/null -w "%{http_code}" --max-time "$TIMEOUT" -L "$url" 2>&1) || http_code="000"
    end_time=$(date +%s%N)
    response_time=$(( (end_time - start_time) / 1000000 ))

    local status_text
    case "$http_code" in
        200) status_text="OK";;
        201) status_text="Created";;
        204) status_text="No Content";;
        301) status_text="Moved Permanently";;
        302) status_text="Found";;
        304) status_text="Not Modified";;
        400) status_text="Bad Request";;
        401) status_text="Unauthorized";;
        403) status_text="Forbidden";;
        404) status_text="Not Found";;
        500) status_text="Internal Server Error";;
        502) status_text="Bad Gateway";;
        503) status_text="Service Unavailable";;
        000) status_text="Connection Failed";;
        *)   status_text="HTTP $http_code";;
    esac

    if [[ "$http_code" =~ ^2[0-9][0-9]$ ]]; then
        log_ok "HTTP ${http_code} ${status_text} - ${response_time}ms"
    elif [[ "$http_code" =~ ^[34][0-9][0-9]$ ]]; then
        log_warn "HTTP ${http_code} ${status_text} - ${response_time}ms"
    else
        log_fail "HTTP ${http_code} ${status_text} - ${response_time}ms"
        send_alert "http" "$url" "HTTP check failed: $http_code"
    fi

    # 记录延迟历史
    LATENCY_HISTORY+=("$(date '+%H:%M:%S'): ${response_time}ms")
    [[ ${#LATENCY_HISTORY[@]} -gt $HISTORY_LIMIT ]] && LATENCY_HISTORY=("${LATENCY_HISTORY[@]: -$HISTORY_LIMIT}")

    log "INFO" "HTTP check: $url -> $http_code (${response_time}ms)"
}

# ============================================================
# 发送告警通知
# ============================================================
send_alert() {
    local type="$1"
    local target="$2"
    local message="$3"

    log "ALERT" "$type | $target | $message"

    if [[ -z "$WEBHOOK" ]]; then
        return 0
    fi

    # 构造告警消息
    local emoji color
    case "$type" in
        ping)   emoji="📡"; color="#ff4444" ;;
        port)   emoji="🚪"; color="#ff8800" ;;
        http)   emoji="🌐"; color="#cc0000" ;;
        dns)    emoji="🔍"; color="#8800ff" ;;
        *)      emoji="⚠️";  color="#888888" ;;
    esac

    local payload
    payload=$(cat << EOF
{
    "attachments": [{
        "color": "$color",
        "title": "$emoji NetWatch 告警",
        "fields": [
            {"title": "类型", "value": "$type", "short": true},
            {"title": "目标", "value": "$target", "short": true},
            {"title": "信息", "value": "$message", "short": false}
        ],
        "footer": "netwatch $(date '+%Y-%m-%d %H:%M:%S')"
    }]
}
EOF
)

    "$CURL_CMD" -s -X POST "$WEBHOOK" \
        -H 'Content-Type: application/json' \
        -d "$payload" > /dev/null 2>&1 || true
}

# ============================================================
# 显示顶部横幅
# ============================================================
show_banner() {
    echo ""
    echo -e "${BOLD}${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "${BOLD}${CYAN}  netwatch${NC} ${DIM}v1.0.0${NC} ${BOLD}网络诊断仪表板${NC}"
    echo -e "${BOLD}${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo ""
}

# ============================================================
# 实时监控模式
# ============================================================
monitor_loop() {
    local host="$1"
    local port="${2:-}"

    show_banner
    echo -e "  模式: ${BOLD}${MAGENTA}${MODE}${NC} | 目标: ${BOLD}${GREEN}${host}${NC} | 间隔: ${INTERVAL}s | 超时: ${TIMEOUT}s"
    echo -e "  ${DIM}Ctrl+C 退出${NC}"
    echo ""

    while true; do
        echo -e "${DIM}$(date '+%Y-%m-%d %H:%M:%S')${NC}"
        echo -e "${CYAN}────────────────────────────────────────${NC}"

        case "$MODE" in
            ping)       do_ping "$host" ;;
            traceroute) do_traceroute "$host"; break ;;
            dns)        do_dns "$host"; break ;;
            port)       do_port_check "$host" "${port:-80}" ;;
            http)       do_http_check "http://${host}:${port:-80}";;
            all)
                do_ping "$host"
                echo ""
                do_http_check "http://${host}:${port:-80}"
                echo ""
                do_dns "$host"
                ;;
            *)
                log_fail "未知模式: $MODE"
                exit 1
                ;;
        esac

        echo ""
        sleep "$INTERVAL"
    done
}

# ============================================================
# 批量检测 (配置文件模式)
# ============================================================
batch_check() {
    if [[ ! -f "$CONFIG_FILE" ]]; then
        log "ERROR" "配置文件不存在: $CONFIG_FILE"
        echo -e "${RED}错误: 配置文件不存在: $CONFIG_FILE${NC}"
        echo "使用 -C 指定配置文件，或创建默认配置: config/targets.conf"
        exit 1
    fi

    show_banner
    echo -e "  配置文件: ${CONFIG_FILE}"
    echo -e "  模式: ${BOLD}${MAGENTA}${MODE}${NC}"
    echo ""

    while IFS= read -r line; do
        # 跳过注释和空行
        [[ "$line" =~ ^[[:space:]]*# ]] && continue
        [[ -z "$line" ]] && continue

        # 解析 host[:port][#label]
        local host port label
        host=$(echo "$line" | cut -d':' -f1 | cut -d'#' -f1)
        port=$(echo "$line" | grep ':' | cut -d':' -f2 | cut -d'#' -f1 || echo "")
        label=$(echo "$line" | grep '#' | cut -d'#' -f2 || echo "")

        [[ -z "$host" ]] && continue

        echo -e "${BOLD}${BLUE}▶ ${label:-${host}}${NC}"

        case "$MODE" in
            ping)       do_ping "$host" ;;
            traceroute) do_traceroute "$host" ;;
            dns)        do_dns "$host" ;;
            port)
                if [[ -n "$port" ]]; then
                    do_port_check "$host" "$port"
                else
                    echo -e "  ${YELLOW}跳过: 需要指定端口 (host:port)${NC}"
                fi
                ;;
            http)       do_http_check "http://${host}:${port:-80}" ;;
            all)
                do_ping "$host"
                echo ""
                do_http_check "http://${host}:${port:-80}"
                echo ""
                ;;
        esac

        echo ""
    done < "$CONFIG_FILE"
}

# ============================================================
# 生成 JSON 报告
# ============================================================
generate_report() {
    local report_file="${1:-${REPORT_FILE}}"
    local host="${2:-}"

    echo -e "${DIM}正在生成报告...${NC}"

    local timestamp
    timestamp=$(date -u '+%Y-%m-%dT%H:%M:%SZ')

    local report_json
    report_json=$(cat << EOF
{
    "report_generated": "${timestamp}",
    "tool": "netwatch",
    "version": "1.0.0",
    "mode": "${MODE}",
    "config": "${CONFIG_FILE}",
    "ping_history": $(printf '%s\n' "${PING_HISTORY[@]:-}" | jq -R . | jq -s .),
    "latency_history": $(printf '%s\n' "${LATENCY_HISTORY[@]:-}" | jq -R . | jq -s .),
    "packet_loss": "${PACKET_LOSS}%",
    "last_status": "${LAST_STATUS}"
}
EOF
)

    echo "$report_json" | jq . > "$report_file" 2>/dev/null || echo "$report_json" > "$report_file"
    log_info "报告已生成: $report_file"
}

# ============================================================
# 主入口
# ============================================================
main() {
    init
    parse_args "$@"

    log "INFO" "netwatch started - mode=$MODE target=${TARGET:-config} interval=${INTERVAL}s"

    # 报告模式
    if [[ "${REPORT_MODE:-0}" == "1" ]]; then
        generate_report
        exit 0
    fi

    # 有指定目标 → 单目标实时监控
    if [[ -n "$TARGET" ]]; then
        monitor_loop "$TARGET" "$TARGET_PORT"
    else
        # 使用配置文件批量检测
        batch_check
    fi
}

main "$@"
