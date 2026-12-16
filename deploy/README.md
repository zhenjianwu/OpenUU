# OpenUU 香港 / 自建跨网寻址与打洞中继部署指南

OpenUU 支持以下连接路径：
1. **同局域网 mDNS 直连**（`< 2ms`）
2. **国内原生公网 IPv6 端到端直连**（`10 ~ 35ms`，零服务器带宽消耗）
3. **IPv4 STUN / UDP 打洞 P2P 直连**（`15 ~ 45ms`，零中继流量）
4. **HTTPS/WSS 443 中继**（穿透移动对称型 NAT4 / 企业防火墙）。默认使用 OpenUU 中继，也可配置自建 `iroh-relay`。

---

## 3 分钟在香港云服务器一键部署

推荐规格：**1 核 1G 内存** 轻量香港云服务器（如阿里云香港 / 腾讯云香港轻量 30M~200M 峰值，无需 ICP 备案）。

### 1. 准备域名与防火墙
- 将两个子域名（如 `coord.yourdomain.com` 与 `relay.yourdomain.com`）A 记录解析到香港服务器公网 IP。
- 在云安全组放行端口：
  - **TCP `80`, `443`**（HTTPS 寻址 + WebSocket 穿透中继，抗运营商 UDP 封锁）
  - **UDP `443`, `7842`**（按需启用 HTTP/3 和 QUIC 地址探测）。普通自建中转无需开放 UDP 3478。

### 2. 启动服务
在香港服务器上克隆仓库并执行：

```bash
cd deploy
export OPENUU_COORD_DOMAIN=coord.yourdomain.com
export OPENUU_RELAY_DOMAIN=relay.yourdomain.com
docker compose up -d --build
```

验证健康状态：
```bash
curl https://coord.yourdomain.com/health
# 返回: {"registered_devices":0,"service":"openuu-coord","status":"ok"}
```

### 3. 在两台 Mac 的 OpenUU 中填入地址
打开 **OpenUU -> 设置与日志 -> 跨网穿透与自建中继**：
- **9位设备码寻址服务 (Coord URL)**：`https://coord.yourdomain.com`
- **自建打洞/中继服务器 (Relay URL)**：`https://relay.yourdomain.com`

保存后，被控端（Host）启动即自动注册本机 **9 位数字设备码**；控制端（Client）只需输入这 9 位设备码 + 首次配对口令即可秒连，后续在「已信任设备」列表点击即可免密一键重连。

### 可选的公共 STUN 节点

官方灰云中转域名 `openuu-relay.1kb.ren` 同时提供 UDP 3478 上的 STUN Binding。原生端和网页端将它与五家第三方服务并发探测。自建中转地址不会自动加入公共列表。

仅在需要单独提供 STUN 的公网主机上使用 [docker-compose.stun.yml](./docker-compose.stun.yml)。先确认 UDP 3478 空闲并可从公网直达。仓库默认的 `docker-compose.yml` 已把该端口映射给中转容器，不能同时绑定。已有自建用户可保持原状。

在使用 nftables 和 systemd 的 Linux 公网节点上，可从 `deploy/` 目录执行以下命令。限速规则仅匹配发往本机 IPv4 UDP 3478 的外部流量，每秒每个来源允许 50 个包，总计允许 2000 个包，另有短时突发额度。

```bash
sudo install -d /opt/openuu-stun
sudo install -m 0644 stun-limits.nft /opt/openuu-stun/
sudo install -m 0644 openuu-stun-limits.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now openuu-stun-limits
docker compose -f docker-compose.stun.yml up -d
docker compose -f docker-compose.stun.yml ps
```

该容器仅运行 STUN，禁用 TURN 转发。用外部网络发送 Binding 请求并校验公网映射，HTTP 健康检查无法验证 UDP 通路。
