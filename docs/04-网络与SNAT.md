# 网络与 SNAT：跨网段节点怎么到 192.168.xx.116

打印机在 `192.168.xx.0/24`，部分节点在其它网段（如 89 在 `192.168.xx.0/24`），需要经 OpenWrt 网关转 tailscale，并且回程地址必须能被网关认。

## 拓扑（89 这种跨网段情况）

```
89 (192.168.xx.124)
   → 192.168.xx.1 (默认网关)
   → 192.168.xx.216  Redmi AX5 / OpenWrt 19.07（tailnet 100.xx.xx.49）
   → tailscale0 → 192.168.xx.116:631
```

在 89 上直接去 ping 打印机不通，`traceroute` 在网关之后就没响应了；网关自身 ping 打印机却通（约 20ms）。说明路由有、问题是源地址不回程。

## 解决一：整段子网 SNAT

在 216 上把整个 `192.168.xx.0/24` 经 tailscale 出去的流量都伪造成 216 自身地址：

```bash
iptables -t nat -A POSTROUTING -s 192.168.xx.0/24 -o tailscale0 -j MASQUERADE
```

并写进 `/etc/firewall.user` 持久化（防火墙重载后仍生效）。

### 历史教训

原先写的是两条单机规则（只给 .142 和 .164 伪装），结果新来的 89（.124）拿不到回程，无法连打印机。做到网段级才是正确粒度。

## 解决二：同网段节点用 LAN 网关静态路由（E470 / 08）

E470（`192.168.xx.132`）与 08（`192.168.xx.120`）都在 `192.168.xx.0/24` 里，而 05（`192.168.xx.254`）同段、已能直连打印机且 `net.ipv4.ip_forward=1`。这种情况下不用碰 tailscale，加一条普通静态路由即可：

```bash
ip route add 192.168.xx.0/24 via 192.168.xx.254        # 验证
nmcli con mod "<连接名>" +ipv4.routes "192.168.xx.0/24 192.168.xx.254"   # 持久化
```

写完 `ip route get 192.168.xx.116` 应显示 `via 192.168.xx.254 dev <本机网卡>`。重启后会随 NetworkManager 连接自动恢复（落在 `/etc/NetworkManager/system-connections/` 的 `[ipv4]` 段，`route1=...`）。

### 为什么不能拿 tailnet 地址当下一条跳

```bash
ip route add 192.168.xx.0/24 via 100.xx.xx.5 dev tailscale0
# Error: Nexthop has invalid gateway
```

网关不在直连网段，内核直接拒绝。加 `onlink` 后内核接受，但包进了 tailscaled，而本机未接受子网路由，tailscaled 不知道这个段归谁，ping 仍是 100% 丢包。

### 为什么不干脆开 accept-routes

`tailscale set --accept-routes=true` 确实能到达（路由进表 52，`ip rule` 5270 使内核优先查它），但会把这台机器**所在**的同段（又是别的节点宣告的）流量也接管进隧道，自己绕自己。E470 一开始就是 `RouteAll=false`，08 原本是 `true`，后者已改为 `false` 并用静态路由。

需要分清两件事：

- **accept-routes**（接受）多台同时开不冲突，每台只在自己内核里装一条「去某段找某台」的本地路由。
- **advertise-routes**（宣告）才是唯一冲突源：同一网段被两台同时宣告，tailnet 就不知道该交给谁。

### 依赖与副作用

- 客户端只依赖「网关机在线且转发开着」，网关重启期间打印会失败，恢复后重发即可。
- 关掉 accept-routes 后，该机会同时失去到其它被宣告网段（如 `192.168.xx.0/24`、`...57/60`、`...56/61`）的路由；有需要时逐段加静态路由。

## 操作步骤（SNAT 那条路）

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
