#!/usr/bin/env bash
# 验收脚本：查队列 → 查设备能力 → （可选）打一页中文测试页 → 回执核对
# 用法: ./verify.sh [-p|--print] [-q 队列名] [-i 打印机IP]
set -uo pipefail

QUEUE="Lenovo_LJ3303DN"
PRINTER_IP="192.168.xx.116"
DO_PRINT=0
while [ $# -gt 0 ]; do
  case "$1" in
    -p|--print) DO_PRINT=1 ;;
    -q) QUEUE="$2"; shift ;;
    -i) PRINTER_IP="$2"; shift ;;
    *) echo "未知参数 $1"; exit 2 ;;
  esac
  shift
done
URI="ipp://${PRINTER_IP}/ipp/print"
DIR=$(cd "$(dirname "$0")/.." && pwd)

ok() { printf '  \033[32m✓\033[0m %s\n' "$*"; }
bad(){ printf '  \033[31m✗\033[0m %s\n' "$*"; }
sec(){ printf '\n== %s\n' "$*"; }

sec "1. 队列"
lpstat -p "$QUEUE" || { bad "没有队列 $QUEUE"; exit 1; }
grep -n 'cupsFilter2' "/etc/cups/ppd/${QUEUE}.ppd" 2>/dev/null \
  && ok "过滤链已指向 gs-pclx" \
  || bad "PPD 里没有 gs-pclx 过滤行（需要重跑 install-node.sh）"

sec "2. 设备能力（${PRINTER_IP}）"
TMP=$(mktemp)
cat > "$TMP" <<EOF
{
  OPERATION Get-Printer-Attributes
  GROUP operation-attributes-tag
  ATTR charset attributes-charset utf-8
  ATTR naturalLanguage attributes-natural-language en
  ATTR uri printer-uri \$uri
  ATTR keyword requested-attributes document-format-supported,media-default,orientation-requested-supported
}
EOF
ATTR=$(ipptool -tv "$URI" "$TMP" 2>&1 | tail -20)
rm -f "$TMP"
echo "$ATTR" | grep -q 'application/vnd.hp-PCLXL' && ok "设备支持 PCL-XL（我们的目标格式）" \
  || bad "设备未声明 PCL-XL，检查队列 URI 是否正确"
echo "$ATTR" | grep -q 'application/pdf' \
  && bad "设备居然支持 PDF？与本项目前提不符，请重新校定基线" \
  || ok "设备不支持 PDF（结论成立，必须本机转 PCL-XL）"

if [ "$DO_PRINT" -eq 1 ]; then
  sec "3. 打印中文测试页"
  OUT=$(mktemp -d)
  cp "$DIR/reports/report.html" "$OUT/report.html"
  weasyprint "$OUT/report.html" "$OUT/report.pdf" >/dev/null 2>&1 \
    && pdfinfo "$OUT/report.pdf" | grep -E 'Pages|Page size' \
    && ok "weasyprint 渲染完成" \
    || { bad "渲染失败（装 weasyprint / fonts-noto-cjk 了吗？）"; exit 1; }
  STAMP="全链路自检-$(date +%H%M%S)"
  lp -d "$QUEUE" -o media=A4 -t "$STAMP" "$OUT/report.pdf" \
    && ok "已提交作业 $STAMP"

  sec "4. 等设备回执（最多 90 秒）"
  GJ=$(mktemp)
  cat > "$GJ" <<EOF
{
  OPERATION Get-Jobs
  GROUP operation-attributes-tag
  ATTR charset attributes-charset utf-8
  ATTR naturalLanguage attributes-natural-language en
  ATTR uri printer-uri \$uri
  ATTR keyword which-jobs all
  ATTR keyword requested-attributes job-name,job-state,job-impressions-completed
}
EOF
  for i in $(seq 1 18); do
    sleep 5
    RES=$(ipptool -tv "$URI" "$GJ" 2>&1 | grep -A2 -F "$STAMP" | head -6)
    echo "$RES" | grep -q 'job-state .*completed' && break
  done
  rm -f "$GJ"
  if echo "$RES" | grep -q 'job-state .*completed'; then
    ok "设备回执 completed"
    IMP=$(echo "$RES" | grep -o 'job-impressions-completed .* = [0-9]*' | grep -o '[0-9]*$')
    NC=$(pdfinfo "$OUT/report.pdf" | awk '/Pages/{print $2}')
    if [ -n "$IMP" ] && [ "$IMP" -ge 1 ]; then
      ok "impressions=${IMP}（PDF 页数 ${NC}）"
    else
      bad "impressions=0，作业被接受但没出纸"
    fi
  else
    bad "未等到 completed，用 ipptool Get-Job-Attributes 查具体状态"
  fi
  rm -rf "$OUT"
fi

sec "完成。请肉眼确认纸上：中文标题完整、边框方正、TOP 在上端"
