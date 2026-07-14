#!/bin/sh
# check-router.sh - Detect double-router (NAT behind NAT) setups and
#                   guess the router's MAC address. (macOS / Linux)

TARGET=168.126.63.1   # KT DNS (kns.kornet.net)
MAX_HOPS=5   # home routers only appear at the start of the path

# ---- colors (auto-disabled when output is not a terminal) ----
ESC=$(printf '\033')
if [ -t 1 ]; then
    RST="${ESC}[0m"; BLD="${ESC}[1m"
    RED="${ESC}[1;31m"; GRN="${ESC}[1;32m"; YLW="${ESC}[1;33m"; CYN="${ESC}[36m"; DIM="${ESC}[2m"
else
    RST=""; BLD=""; RED=""; GRN=""; YLW=""; CYN=""; DIM=""
fi

printf '%s\n' "${CYN}== Tracing route to ${TARGET} (max ${MAX_HOPS} hops)... ==${RST}"

# Default gateway from the routing table: the 1st router is found here
# instantly and reliably, even when it ignores traceroute probes.
GATEWAY=$(route -n get default 2>/dev/null | awk '/gateway:/{print $2}')
[ -z "$GATEWAY" ] && GATEWAY=$(ip route show default 2>/dev/null | awk '{print $3; exit}')

# macOS: use ICMP probes (-I); routers often ignore UDP but answer ICMP.
# (macOS traceroute is setuid root, so -I needs no sudo.)
TR_OPTS=""
[ "$(uname)" = "Darwin" ] && TR_OPTS="-I"
TRACE_OUT=$(traceroute $TR_OPTS -n -q 1 -w 1 -m "$MAX_HOPS" "$TARGET" 2>/dev/null)
[ -z "$TRACE_OUT" ] && TRACE_OUT=$(traceroute -n -q 1 -w 1 -m "$MAX_HOPS" "$TARGET" 2>/dev/null)
if [ -z "$TRACE_OUT" ]; then
    printf '%s\n' "${RED}traceroute 실행에 실패했습니다. traceroute 설치 여부를 확인해 주세요.${RST}"
    exit 1
fi

HOPS=$(printf '%s\n' "$TRACE_OUT" | awk 'NR>1 {print $2}')

# Home-router private ranges: 192.168.0.0/16, 172.16.0.0/12
# (10.x is private too, but usually the ISP's internal network.)
is_router_ip() {
    case "$1" in
        192.168.*) return 0 ;;
        172.1[6-9].*|172.2[0-9].*|172.3[0-1].*) return 0 ;;
        *) return 1 ;;
    esac
}

get_mac() {
    arp -n "$1" 2>/dev/null | grep -oE '([0-9a-fA-F]{1,2}:){5}[0-9a-fA-F]{1,2}' | head -n 1
}

BORDER="+-----+-----------------+-------------------+--------------------+"
ROW_FMT="| %3s | %-15s | %-17s | %-18s |"

echo ""
printf '%s\n' "$BORDER"
printf "${ROW_FMT}\n" "Hop" "IP Address" "MAC Address" "Type"
printf '%s\n' "$BORDER"

set -f  # keep '*' hops from being glob-expanded
ROUTERS=""
MACS=""
COUNT=0
N=1
for ip in $HOPS; do
    # Hop 1 unresponsive? Fall back to the routing table's gateway.
    if [ "$N" -eq 1 ] && [ "$ip" = "*" ] && [ -n "$GATEWAY" ]; then
        ip="$GATEWAY"
    fi
    MAC="-"
    TYPE="Public"
    COLOR=""
    if [ "$ip" = "*" ]; then
        TYPE="No response"
        COLOR="$DIM"
    elif is_router_ip "$ip"; then
        COUNT=$((COUNT + 1))
        TYPE="Router $COUNT (private)"
        ROUTERS="$ROUTERS $ip"
        M=$(get_mac "$ip")
        if [ -n "$M" ]; then MAC="$M"; else M="-"; fi
        MACS="$MACS $M"
        COLOR="$YLW"
    else
        case "$ip" in
            10.*) TYPE="ISP internal"; COLOR="$DIM" ;;
        esac
    fi
    printf "${COLOR}${ROW_FMT}${RST}\n" "$N" "$ip" "$MAC" "$TYPE"
    N=$((N + 1))
done
printf '%s\n' "$BORDER"

# ---- Korean summary ----
echo ""
printf '%s\n' "${BLD}== 요약 ==${RST}"
if [ "$COUNT" -eq 0 ]; then
    printf '%s\n' "사설 IP 대역의 공유기가 감지되지 않았습니다."
elif [ "$COUNT" -eq 1 ]; then
    printf '%s\n' "${GRN}단일 공유기 환경입니다.${RST}"
else
    printf '%s\n' "${RED}이중 공유기 환경입니다! (공유기 ${COUNT}개 감지)${RST}"
fi

I=1
for ip in $ROUTERS; do
    M=$(echo $MACS | awk -v i="$I" '{print $i}')
    if [ "$M" != "-" ] && [ -n "$M" ]; then
        printf '%s\n' "  - ${I}차 공유기: ${YLW}${ip}${RST} (MAC ${YLW}${M}${RST})"
    else
        printf '%s\n' "  - ${I}차 공유기: ${YLW}${ip}${RST}"
    fi
    I=$((I + 1))
done

if [ "$COUNT" -ge 2 ]; then
    printf '%s\n' "포트 포워딩은 ${BLD}모든 공유기에서 각각${RST} 설정해야 합니다."
fi
if [ "$COUNT" -ge 1 ]; then
    echo ""
    printf '%s\n' "${DIM}* MAC은 내 컴퓨터와 연결된 어댑터 기준이며, ARP 특성상 1차 공유기만 조회됩니다.${RST}"
    printf '%s\n' "${DIM}* 공유기 라벨의 MAC과는 끝자리가 1~2 정도 다를 수 있습니다 (WAN/LAN/WLAN 어댑터).${RST}"
fi
