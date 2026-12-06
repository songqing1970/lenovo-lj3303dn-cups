# 联想 LJ3303DN 多节点 CUPS 接入（PDF → PCL-XL）

把这个办公室激光打印机接进一堆 Linux 节点，并让「本机写 HTML → 本机渲染 → 本机打印」整条链路出竖版 A4 纸。

- 设备：Lenovo LJ3303DN / LJ3803DN Series，设备名 `LEN30-XXXX`，固定 IP `192.168.xx.116`（IPP 631 / RAW 9100）
- 设备能力：`PCL / PCLXL / PostScript / SPL / image/urf / text-plain / octet-stream`，**不含 PDF**
- 队列名：`Lenovo_LJ3303DN`（八台机器统一）

## 一、问题与根因

PDF 直接透传给设备 → 整页顺时针转 90°、右边被裁掉，表现为「横着、没头没尾」。原因是设备自带的 PDF 解释器残缺，而不是 PDF 自身有问题（两代渲染器 595.276×841.89pt 与 594.96×841.92pt、Page rot 均为 0，PPD 逐行比对也一致）。

反向验证：向设备直接提交 `document-format=application/pdf` 会被当场拒绝 `client-error-document-format-not-supported`；设备 `document-format-supported` 里根本没有 PDF。

## 二、方案

不再让 PDF 进入设备。每台节点在本机 CUPS 里插一段过滤链：

```
文档 → (weasyprint/chrome 等) PDF → CUPS 过滤器 gs-pclx → PCL-XL 600dpi → ipp://192.168.xx.116/ipp/print → 出纸
```

过滤器就一段 ghostscript：`-sDEVICE=pxlmono -r600 -sPAPERSIZE=a4`。

## 三、快速开始（任意 Debian 12/13 节点）

```bash
sudo ./scripts/install-node.sh          # 装打印栈 + 渲染栈 + 建队列
./scripts/verify.sh                     # 校验设备能力、打印测试页、核对回执
```

装完即可用：

```bash
weasyprint report.html report.pdf
lp -d Lenovo_LJ3303DN -o media=A4 report.pdf
# 双面（长边翻转）
lp -d Lenovo_LJ3303DN -o media=A4 -o Duplex=DuplexNoTumble report.pdf
```

## 四、已接入节点（2026-12-04 六台 + 2026-12-05 追加两台）

| 节点 | 主机 | 内网 | tailnet | 网络到打印机 | 实测作业 | 页数 |
| --- | --- | --- | --- | --- | --- | --- |
| 108 | node-108 | 192.168.xx.142 / .164 | 100.xx.xx.108 | 直连 | 108全链路报告 | 1 |
| 616 | node-616 | 192.168.xx.6 | 100.xx.xx.6 | 直连 | 616全链路测试报告 | 2 |
| 86 | node-86 | 192.168.xx.2 | 100.xx.xx.86 | 直连 | 86全链路报告 | 4 |
| L480 | node-L480 | — | — | 新队列直连 | L480直连-第1页 | 1 |
| 87 | node-87 | 192.168.xx.118 | 100.xx.xx.87 | 直连 | 87打印测试页 | 1 |
| 89 | node-89 | 192.168.xx.124 | 100.xx.xx.89 | 经 216 整段 SNAT + tailscale | 89全链路报告 | 1 |
| E470 | node-E470 | 192.168.xx.132 | 100.xx.xx.61 | 静态路由经 05（192.168.xx.254） | 测试页 | 1 |
| 08 | node-08 | 192.168.xx.120 | 100.xx.xx.21 | 静态路由经 05（192.168.xx.254） | 测试页 | 1 |

全部作业设备回执 `job-state=completed` 且 `job-impressions-completed` 等于实际页数，出纸竖版、中文完整、边框方正。

最后两台与打印机不在同一网段：它们在 `192.168.xx.0/24` 里，用同段内已能到达打印机的 05 做 LAN 网关，而不是启用 tailscale 的 accept-routes，详见 `docs/04`。

## 五、验收判据

1. `/var/log/cups/error_log` 出现 `gs-pclx (application/vnd.cups-pdf to printer/Lenovo_LJ3303DN/application/vnd.hp-PCLXL, cost 0)`
2. 设备 `Get-Jobs` 回执 `job-state=completed`、`job-impressions-completed = 页数`
3. 肉眼：中文标题完整、页面边框方正、TOP 在上端而不是竖排到左侧
4. 双面作业额外看纸：第 2 页是否印在第 1 页背面（设备不把 `sides` 当可查询作业属性，回执不可作依据）

## 六、双面打印（2026-12-06）

设备其实支持自动双面：`sides-supported = one-sided, two-sided-long-edge, two-sided-short-edge`，但 `sides-default = one-sided`。

之前一直单面的原因是过滤器：老版 `gs-pclx` 只读 `$6`（输入文件）、不读 `$5`（作业选项串），也从不给 gs 传 `-dDuplex`，所以 `lp -o Duplex=DuplexNoTumble` 在 CUPS 里是对的，到过滤器这层被吞掉。

修法：过滤器解析 `$5` 里的 `Duplex=DuplexNoTumble` / `sides=two-sided-long-edge`（及短边对应值），对应加 `-dDuplex=true -dTumble=false|true`。PPD 不用改，`Duplex` 选项本来就在里面。已发布版见 `scripts/gs-pclx`，排查过程与验证方法见 `docs/06-双面打印.md`。

```bash
lp -d Lenovo_LJ3303DN -o media=A4 -o Duplex=DuplexNoTumble report.pdf   # 长边
lp -d Lenovo_LJ3303DN -o media=A4 -o Duplex=DuplexTumble  report.pdf   # 短边
```

队列默认仍是单面（`*DefaultDuplex: None`）。要整体改成默认双面可执行 `lpoptions -p Lenovo_LJ3303DN -o Duplex=DuplexNoTumble`。

## 七、仓库结构

```
scripts/install-node.sh     一键装栈并建队列（幂等，可重复跑）
scripts/gs-pclx             CUPS 过滤器（PDF → PCL-XL 600dpi A4，含双面选项解析）
scripts/verify.sh           能力探测 + 队列检查 + 测试页打印 + 回执核对
docs/01-根因分析.md          为什么必须本机转 PCL-XL
docs/02-统一接入方案.md      队列/PPD/过滤链的具体做法
docs/03-排障手册.md          试过并且做不通的路，别再重试
docs/04-网络与SNAT.md        跨网段节点（89）整段伪装；同网段节点（E470/08）经 LAN 网关静态路由
docs/05-节点清单.md          八台机器的实际配置与测试记录
docs/06-双面打印.md          设备双面能力、过滤器缺口的根因与修法、部署进度
reports/report.html          全链路测试页模板（中文，含 TOP/BOTTOM 方向标）
```

## 八、注意

- 队列 URI 写死 `192.168.xx.116`，机器搬离这个网段就打不了。跨网要用网关 SNAT（见 `docs/04`）或现场 VPN，或改用共享队列（在一台常在线节点上开 `Share printers`，其它机器连 `ipp://<该节点>:631/printers/Lenovo_LJ3303DN`）。
  另一种低成本做法：找一个同段、已能到打印机的机器做转发网关，在客户端加静态路由指向它（`docs/04` 有完整步骤）。前提是网关机 `net.ipv4.ip_forward=1`。
- 不要拿 tailnet 地址当下一条跳：`ip route add ... via 100.xx.xx.x dev tailscale0` 会报 `Nexthop has invalid gateway`，加 `onlink` 后内核虽然接受，但 tailscaled 不认识该目的段，包全部丢弃。
- 设备不支持 IPP `Resume-Printer`，缺纸/卡纸只能现场处理；出纸托盘满会报 `output-area-full`。
- 别用 `-m everywhere` + `image/urf` 直通，设备会拒收作业。

## 九、已打印的实测 PDF

`reports/printed/` 里是各节点 2026-12-04 实际出纸的那一版文件，不是事后重渲的：

- `108全链路测试报告.pdf`（impressions=1）
- `616全链路测试报告.pdf`（impressions=2）
- `联想LJ3303DN接入86全链路报告_PCL版.pdf`（impressions=4）
- `87测试页.pdf`（中文 TOP/BOTTOM 方向页，impressions=1）
- `89全链路测试报告.pdf`（经 216 SNAT + tailscale，impressions=1）

判读方法：竖版 A4、中文标题完整、TOP 在页面上方即为方向正确。

## 关于脱敏

本仓库为公开发布，所有内网地址已按以下规则遮蔽，主机名改成了节点编号：

- `192.168.x.y` → `192.168.xx.y`（隐去网段）
- tailnet `100.a.b.c` → `100.xx.xx.c`（隐去中间两段）
- 各节点主机名 → `node-108` / `node-616` / `node-L480` 这样的节点编号
- 打印机设备序列号 → `LEN30-XXXX`

原理、命令、排障思路全部保留，照着做仍然能复现；只是对外不暴露具体网段。
