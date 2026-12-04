# scripts 使用说明

三个脚本不保存可执行位（通过 API 上传），克隆后先打上：

```bash
chmod +x scripts/*.sh scripts/gs-pclx
```

## install-node.sh

一键把当前机器接成节点，幂等，可重复执行。会装包、写过滤器、建队列、改 PPD、启用队列。

可覆盖的环境变量：

```bash
PRINTER_IP=192.168.xx.116 QUEUE=Lenovo_LJ3303DN sudo ./scripts/install-node.sh
```

## verify.sh

```bash
./verify.sh             # 只查队列 + 设备能力
./verify.sh --print     # 再打一页中文全链路测试页并核对设备回执
./verify.sh -q 队列名 -i 打印机IP
```

退出码非 0 时先看 `docs/03-排障手册.md`。

## gs-pclx

CUPS 过滤器本体，实际位置必须是 `/usr/lib/cups/filter/gs-pclx`（755，root 属主）。单独拿出来放这里是为了方便对比各机是否有漂移：

```bash
md5sum /usr/lib/cups/filter/gs-pclx scripts/gs-pclx
```
