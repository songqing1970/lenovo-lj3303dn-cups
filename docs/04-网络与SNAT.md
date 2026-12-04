# 网络与 SNAT：跨网段节点怎么到 192.168.xx.116

打印机在 `192.168.xx.0/24`，部分节点在其它网段（如 89 在 `192.168.xx.0/24`），需要经 OpenWrt 网关转 tailscale，并且回程地址必须能被网关认。

## 拓扑

```
89 (192.168.xx.124)
   → 192.168.xx.1 (默认网关)
   → 192.168.xx.216  Redmi AX5 / OpenWrt 19.07（tailnet 100.xx.xx.49）
   → tailscale0 → 192.168.xx.116:631
```

在 89 上直接去 ping 打印机不通，`traceroute` 在网关之后就没响应了；网关自身 ping 打印机却通（约 20ms）。说明路由有、问题是源地址不回程。

## 解决：整段子网 SNAT

在 216 上把整个 `192.168.xx.0/24` 经 tailscale 出去的流量都伪造成 216 自身地址：

```bash
iptables -t nat -A POSTROUTING -s 192.168.xx.0/24 -o tailscale0 -j MASQUERADE
```

并写进 `/etc/firewall.user` 持久化（防火墙重载后仍生效）。

### 历史教训

原先写的是两条单机规则（只给 .142 和 .164 伪装），结果新来的 89（.124）拿不到回程，无法连打印机。做到网段级才是正确粒度。

## 操作步骤

```bash
# 登录（OpenWrt 19.07 必须显式开 legacy 算法）
ssh -o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa root@100.xx.xx.49

# 备份防火墙持久化文件，再改
cp /etc/firewall.user /etc/firewall.user.bak.$(date +%Y%m%d%H%M%S)
```

把旧的单机规则删掉，换成整段规则，并同步修改运行时表（否则要等重启才生效）。

验证：

```bash
iptables -t nat -S POSTROUTING | tail -3      # 末行应是整段 MASQUERADE
ip route get 192.168.xx.116                    # dev tailscale0 table 52
```

在 89 上：

```bash
timeout 5 bash -c 'exec 3<>/dev/tcp/192.168.xx.116/631' && echo 631通
timeout 5 bash -c 'exec 3<>/dev/tcp/192.168.xx.116/9100' && echo 9100通
```

ping 可能持续 50% 丢包，但 TCP 正常，不影响 IPP 打印。

## 副作用提示

整段 SNAT 会把 192.168.xx.0/24 所有机器访 tailscale 目的地的源地址都改成 216 的 tailnet IP。排查其它服务时如果看到「对端看到的是 216」，先想到这条规则。
