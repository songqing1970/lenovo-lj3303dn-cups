#!/usr/bin/env bash
# 一键把本机接成 Lenovo_LJ3303DN 的可打印节点（幂等，可重复跑）
# 用法: sudo ./install-node.sh
set -euo pipefail

PRINTER_IP="${PRINTER_IP:-192.168.xx.116}"
QUEUE="${QUEUE:-Lenovo_LJ3303DN}"
URI="ipp://${PRINTER_IP}/ipp/print"

[ "$(id -u)" -eq 0 ] || { echo "请用 root 运行（sudo $0）"; exit 1; }

log() { printf '\n== %s\n' "$*"; }

log "1/6 安装打印栈与渲染栈（Debian 12/13）"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq cups cups-client cups-ipp-utils ghostscript weasyprint fonts-noto-cjk fonts-noto-cjk-extra
systemctl enable --now cups

log "2/6 安装过滤器 /usr/lib/cups/filter/gs-pclx"
cat > /usr/lib/cups/filter/gs-pclx <<'EOS'
#!/bin/sh
# CUPS filter: application/vnd.cups-pdf -> application/vnd.hp-PCLXL
FILE="$6"
[ -z "$FILE" ] && FILE="-"
OUT=$(mktemp /tmp/gspclx.XXXXXX)
gs -q -dNOPAUSE -dBATCH -dSAFER -sDEVICE=pxlmono -r600 -sPAPERSIZE=a4 \
   -sOutputFile="$OUT" "$FILE" >/dev/null 2>&1 || { rm -f "$OUT"; exit 1; }
cat "$OUT"
rm -f "$OUT"
exit 0
EOS
chmod 755 /usr/lib/cups/filter/gs-pclx

log "3/6 连通性检查 ${PRINTER_IP}"
for p in 631 9100; do
  if timeout 5 bash -c "exec 3<>/dev/tcp/${PRINTER_IP}/${p}" 2>/dev/null; then
    echo "  端口 ${p} 通"
  else
    echo "  端口 ${p} 不通 —— 跨网段请先看 docs/04-网络与SNAT.md"
  fi
done

log "4/6 创建队列 ${QUEUE}（driverless PPD）"
lpadmin -p "$QUEUE" -E -v "$URI" -m everywhere 2>&1 | grep -vi deprecat || true

log "5/6 改写 PPD：去掉原有 cupsFilter2，接入 gs-pclx"
PPD="/etc/cups/ppd/${QUEUE}.ppd"
[ -f "$PPD" ] || { echo "找不到 $PPD（上一步建队列失败？）"; exit 1; }
BAK="/etc/cups/ppd/${QUEUE}.ppd.orig-$(date +%Y%m%d%H%M%S)"
cp -p "$PPD" "$BAK"
grep -v '\*cupsFilter2' "$PPD" > /tmp/base.ppd
cat /tmp/base.ppd > "$PPD"
printf '%s\n' '*cupsFilter2: "application/vnd.cups-pdf application/vnd.hp-PCLXL 0 gs-pclx"' >> "$PPD"
lpadmin -p "$QUEUE" -P "$PPD" 2>&1 | grep -vi deprecat || true
rm -f /tmp/base.ppd

log "6/6 启用队列"
cupsaccept "$QUEUE"
cupsenable "$QUEUE"
lpstat -p "$QUEUE"
grep -n 'cupsFilter2' "$PPD"

cat <<EOF

完成。下一步:
  ./verify.sh            检查队列与设备能力
  ./verify.sh --print    打印一页中文全链路测试页并核对回执
日常使用:
  weasyprint report.html report.pdf && lp -d ${QUEUE} -o media=A4 report.pdf
EOF
