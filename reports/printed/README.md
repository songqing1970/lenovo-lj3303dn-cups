# 已打印的实测 PDF

这些是 2026-12-04 各节点实际出纸的那一版文件，不是重新生成的：

| 文件 | 来源节点 | 链路 | 设备回执 |
| --- | --- | --- | --- |
| 108全链路测试报告.pdf | 108 node-108 | 本机 HTML → weasyprint → CUPS → gs-pclx | completed, impressions=1 |
| 616全链路测试报告.pdf | 616 node-616 | 同上 | completed, impressions=2 |
| 联想LJ3303DN接入86全链路报告_PCL版.pdf | 86 debian-86 | 同上 | completed, impressions=4 |
| 87测试页.pdf | 87 debian-87 | 同上（中文 TOP/BOTTOM 方向页） | completed, impressions=1 |
| 89全链路测试报告.pdf | 89 debian-89 | 同上，经 216 SNAT + tailscale | completed, impressions=1 |

判读方法：打开 PDF 看是否为竖版 A4；纸上 TOP 在页面上方、中文标题完整即方向正确。

## 关于 PDF 文件

实际出纸的样例 PDF 已在脱敏时移出本仓库：正文页面上直接印着各节点的内网地址与主机名，无法在不重排版面的前提下删干净。

需要对照原件时向仓库所有者索取；这些文件只保留在本地与私人备份，不上公开仓库。
