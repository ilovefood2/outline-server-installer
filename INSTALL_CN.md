# Outline Server 安装说明书（中文）

本说明对应安装器 `v1.12.3-r8`。它适用于：

- Raspberry Pi / 其他 64 位 ARM Linux：`aarch64` / `arm64`
- AWS EC2 x86_64：`x86_64` / `amd64`
- Ubuntu、Debian、Amazon Linux 2023

本项目基于官方 Outline Server 稳定版 `server-v1.12.3`，并加入以下功能：

1. 新建访问密钥默认监听 TCP/UDP `80`。
2. 每个通过管理 API 创建、读取或列出的访问链接默认以 `&prefix=POST%20` 结尾。
3. 允许持有有效访问密钥的客户端访问服务器可路由到的私有 LAN/VPC 地址。
4. 支持 ARM64 和 x86_64 本地构建。
5. 保持 Outline Manager / Outline Client 的管理方式。

> 重要：本项目是 Shadowsocks 代理，不是传统的全流量企业 VPN。客户端是否把私有 IP 发进代理，还取决于客户端操作系统的路由设置。

---

## 1. 安装前先理解端口

安装后会使用两个端口：

| 端口 | 协议 | 用途 | 是否需要公网开放 |
|---:|---|---|---|
| 管理端口 | TCP | Outline Manager 管理 API | 是，建议只允许管理员 IP |
| `80`（默认） | TCP + UDP | Outline Client 数据流量 | 是，允许客户端来源 |

AWS EC2 包装器默认管理端口为 `443`；树莓派/通用安装器默认随机管理端口。安装结束时会打印实际管理端口，防火墙必须使用打印出来的值。

### 1.1 端口 80 的注意事项

如果机器上已有 Nginx、Apache、Caddy 或其他程序占用 `80`，Shadowbox 无法绑定该端口。先检查：

```bash
sudo ss -lntup | grep -E '(:80|:443)\b' || true
```

可以停止占用端口的服务，或者显式改用其他访问端口：

```bash
sudo ./install.sh --keys-port 443 --prefix "%16%03%01%00%C2%A8%01%01"
```

前缀和端口必须匹配。默认配置是 `80 + POST%20`。

---

## 2. 通用安装前检查

在目标机器执行：

```bash
uname -m
getconf LONG_BIT
free -h
df -h /
```

架构必须是：

- 树莓派：`aarch64`，且 `LONG_BIT` 为 `64`
- EC2：`x86_64`，不要选择 Graviton/ARM 实例

建议至少准备：

- 4 GB RAM（本地构建更稳定）
- 20 GB 可用磁盘
- Docker、Git、Node.js、Go（安装器可自动安装）
- 构建主机的 glibc 为 2.28 或更新版本
- 构建期间可访问 GitHub、Node.js、Go 下载站和 Docker 镜像仓库

首次构建会下载官方源码和依赖，树莓派可能需要几十分钟；EC2 通常更快。

---

## 3. AWS EC2 x86_64 安装（推荐流程）

### 3.1 创建合适的 EC2 实例

请选择：

- x86_64 实例，例如 t3、t3a、m5、c5、m7i
- Ubuntu、Debian 或 Amazon Linux 2023
- 公有子网，并且有到 Internet Gateway 的出站路径
- 建议分配 Elastic IP，避免实例停止/启动后公有 IP 改变

Elastic IP 应关联到位于可上网公有子网的实例：
https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/working-with-eips.html

### 3.2 配置 AWS Security Group

安全组是 EC2 的第一层防火墙。AWS 允许按来源、端口和协议设置入站规则：
https://docs.aws.amazon.com/vpc/latest/userguide/vpc-security-groups.html

建议在安装前建立以下规则：

| 协议 | 端口 | 来源 | 用途 |
|---|---:|---|---|
| TCP | 22 | 你的办公/家庭公网 CIDR | SSH |
| TCP | 443 | 可信管理员公网 CIDR | Outline Manager（EC2 默认） |
| TCP | 80 | 客户端来源 CIDR | Outline Client |
| UDP | 80 | 客户端来源 CIDR | Outline Client |

如果客户端来源无法固定，TCP/UDP 80 可能需要允许 `0.0.0.0/0`；这会暴露代理入口，应使用强密钥并定期轮换。管理端口不建议开放给全网。

如果要访问 VPC 内其他服务器，还必须检查目标服务器的 Security Group 和 Network ACL；本项目不会绕过 AWS 网络策略。

### 3.3 一行安装（不指定 hostname）

在 EC2 实例上直接执行：

```bash
sudo bash -c "$(wget -qO- https://raw.githubusercontent.com/ilovefood2/outline-server-installer/v1.12.3-r8/ec2/bootstrap.sh)"
```

该命令会：

1. 下载 `v1.12.3-r8` 固定版本。
2. 解压到 `/opt/outline-server-installer-v1.12.3-r8`。
3. 检查 x86_64 架构和操作系统。
4. 安装 Docker、Node.js、Go、Git 和构建工具。
5. 构建 `linux/amd64` 的 Shadowbox 镜像。
6. 启动 Shadowbox 和 Watchtower。
7. 自动检测 EC2 公网 IPv4 并生成 Manager JSON。

如果必须使用特定域名或 Elastic IP，也可以显式传入：

```bash
sudo bash -c "$(wget -qO- https://raw.githubusercontent.com/ilovefood2/outline-server-installer/v1.12.3-r8/ec2/bootstrap.sh)" -- --hostname YOUR_ELASTIC_IP_OR_DNS
```

注意：`--` 后面的参数会转发给 EC2 安装器。

### 3.4 检查 EC2 安装结果

安装结束后执行：

```bash
sudo /opt/outline-server-installer-v1.12.3-r8/scripts/status.sh
sudo docker ps -a
sudo docker logs --tail 100 shadowbox
sudo docker image inspect localhost/outline/shadowbox:stable \
  --format 'architecture={{.Architecture}} id={{.Id}}'
```

应看到：

- `shadowbox` 为 `Up`
- 镜像架构为 `amd64`
- 管理端口为 `443`（除非显式覆盖）
- 访问密钥端口为 `80`

---

## 4. Raspberry Pi ARM64 安装

### 4.1 直接从 GitHub 下载固定版本

```bash
wget -O outline-server-r8.tar.gz \
  https://github.com/ilovefood2/outline-server-installer/archive/refs/tags/v1.12.3-r8.tar.gz
tar -xzf outline-server-r8.tar.gz
cd outline-server-installer-1.12.3-r8
chmod +x install.sh raspberrypi/install.sh scripts/*.sh
sudo ./raspberrypi/install.sh
```

指定 DDNS 或公网 IP：

```bash
sudo ./raspberrypi/install.sh --hostname YOUR_PUBLIC_IP_OR_DDNS
```

树莓派包装器默认：

- 访问密钥 TCP/UDP `80`
- `POST%20` 前缀
- LAN 访问开启

### 4.2 通用安装器

如果不需要树莓派专用提示，也可以执行：

```bash
sudo ./install.sh --hostname YOUR_PUBLIC_IP_OR_DDNS
```

通用安装器当前也默认端口 80、`POST%20` 和 LAN 访问。

关闭 LAN 访问：

```bash
sudo ./install.sh --no-lan-access
```

跳过构建并使用已有本地镜像：

```bash
sudo ./install.sh --skip-build \
  --image localhost/outline/shadowbox:stable \
  --hostname YOUR_PUBLIC_IP_OR_DDNS
```

---

## 5. 已安装官方 Outline 时的迁移/升级

### 5.1 推荐：保留访问密钥，只替换容器

如果同一台机器已经通过官方安装器安装过 Outline，不要直接删除 `/opt/outline`。该目录包含访问密钥、证书和服务配置。

先备份：

```bash
sudo tar -C /opt -czf \
  "/root/outline-backup-$(date +%Y%m%d-%H%M%S).tar.gz" outline
```

然后在已解压的项目目录执行：

```bash
sudo ./scripts/uninstall.sh
sudo ./install.sh --rebuild --hostname YOUR_PUBLIC_IP_OR_DDNS
```

`uninstall.sh` 默认只删除 `shadowbox` 和 `watchtower` 容器，不删除 `/opt/outline` 状态。

升级会重新生成管理 API 的随机路径和 TLS 证书，因此安装结束后必须把新打印的 Manager JSON 重新添加到 Outline Manager。访问密钥状态会保留。

### 5.2 完全清空（不可逆）

只有在确定不再需要旧密钥时才执行：

```bash
sudo ./scripts/uninstall.sh --remove-state --remove-image
```

这会删除容器、项目本地镜像和 `/opt/outline`。旧访问密钥无法恢复，除非有备份。

---

## 6. Outline Manager 操作

### 6.1 添加服务器

安装结束时会打印类似：

```json
{"apiUrl":"https://PUBLIC_IP:API_PORT/SECRET_PREFIX","certSha256":"CERTIFICATE_FINGERPRINT"}
```

复制完整 JSON 到 Outline Manager 的“Set up Outline somewhere else”。

安全注意：

- 不要把完整 JSON 发到公开聊天、Issue 或截图中。
- `apiUrl` 中的随机路径和 `certSha256` 相当于管理凭据。
- 如果重新安装后 Manager 显示服务器不可达，使用新 JSON 重新添加服务器。

### 6.2 创建和分享访问密钥

在 Manager 中点击 `Add new key`。本项目返回的链接默认类似：

```text
ss://...@PUBLIC_IP:80/?outline=1&prefix=POST%20
```

前缀会由服务端统一加入以下 API 返回结果：

- 创建密钥：`POST /access-keys`
- 查询单个密钥：`GET /access-keys/<id>`
- 列出全部密钥：`GET /access-keys`

因此从 Manager 复制的新密钥会包含前缀。已经导入客户端的旧链接不会自动改变，需要重新分享或重新导入。

端口说明：

- 新密钥默认使用 `80`。
- 旧密钥如果原来使用其他端口，升级不会自动迁移其监听端口。

### 6.3 绿色圆点

密钥图标上的绿色点表示该密钥最近 5 分钟内有流量。它表示密钥活跃，不单纯表示服务器在线。

---

## 7. 防火墙、路由器和外网验证

### 7.1 树莓派 UFW

安装输出会显示真实管理端口。假设管理端口为 `18501`：

```bash
sudo ufw allow 18501/tcp
sudo ufw allow 80/tcp
sudo ufw allow 80/udp
sudo ufw reload
sudo ufw status
```

### 7.2 家用路由器

将以下端口转发到树莓派的 LAN IP（例如 `10.0.0.33`）：

```text
TCP 管理端口 → 10.0.0.33:管理端口
TCP 80       → 10.0.0.33:80
UDP 80       → 10.0.0.33:80
```

建议给树莓派设置 DHCP reservation，避免 LAN IP 改变。

### 7.3 AWS EC2

AWS 不使用家用路由器端口转发；必须在 Security Group 放行端口，并确认实例位于可接收公网流量的公有子网。

安装器出现 `Checking host firewall ... BLOCKED` 时，通常意味着：

- Security Group 没放行管理端口或 80；
- 系统 UFW/firewalld 拦截；
- 实例没有公网 IPv4/EIP；
- 路由表没有 Internet Gateway；
- ISP/上游网络阻断了测试请求。

### 7.4 本机监听检查

```bash
sudo ss -lntup | grep -E '(:80|:443|:18501)\b' || true
sudo docker ps --format 'table {{.Names}}\t{{.Status}}\t{{.Image}}'
```

看到端口监听只证明本机服务启动，不代表公网端口已经放行。

---

## 8. LAN/VPC 访问

### 8.1 服务端行为

本项目的 Shadowbox 镜像在开启 LAN 访问时允许：

- RFC1918 IPv4：`10.0.0.0/8`、`172.16.0.0/12`、`192.168.0.0/16`
- IPv6 ULA：`fc00::/7`
- 其他可路由的 global-unicast 地址

仍会拒绝 loopback、multicast、未指定地址等非普通单播目标。

安装器会：

- 启动 `--allow_private_targets`；
- 使用 host networking；
- 调整 Linux `rp_filter` 以减少多网卡 UDP 回包被丢弃的情况。

它不会自动修改 AWS VPC 安全组，也不会把客户端操作系统的私有网段强行加入隧道。

### 8.2 桌面客户端路由

安装结束时会打印检测到的 LAN 网段。假设网段为 `10.0.0.0/24`：

macOS（将 `utun10` 换成实际 Outline 接口）：

```bash
sudo route add -net 10.0.0.0/24 -interface utun10
curl --connect-timeout 3 http://<LAN_DEVICE_IP>
```

Linux：

```bash
sudo ip route add 10.0.0.0/24 dev tun0
curl --connect-timeout 3 http://<LAN_DEVICE_IP>
```

Windows PowerShell（管理员）：

```powershell
Get-NetAdapter | Select Name, InterfaceIndex
New-NetRoute -DestinationPrefix '10.0.0.0/24' -InterfaceIndex <INDEX> -NextHop 0.0.0.0
```

路由通常在 VPN 断开或系统重启后失效，需要重新添加。macOS 可使用项目内的持续监控脚本：

```bash
./scripts/macos_lan_route.sh 10.0.0.0/24
```

### 8.3 iOS/Android

手机通常不能添加自定义路由。可以把 LAN 服务映射到树莓派：

```bash
sudo ./scripts/lan_proxy.sh install
sudo ./scripts/lan_proxy.sh add 8080 10.0.0.1:80
sudo ./scripts/lan_proxy.sh add-nat 3389 10.0.0.175:3389
sudo ./scripts/lan_proxy.sh list
```

然后通过客户端访问：

```text
http://<PI_LAN_IP>:8080
RDP 到 <PI_LAN_IP>:3389
```

如果不再需要某个端口：

```bash
sudo ./scripts/lan_proxy.sh remove 8080
sudo ./scripts/lan_proxy.sh remove 3389
```

这些代理是 Pi 上的本地转发，不是新的 Outline 访问密钥端口。不要把 `8080`、`3389` 写进 Outline 客户端密钥链接。

---

## 9. 日常运维命令

在项目目录执行：

```bash
# 查看容器、Manager JSON、最近日志和 LAN 状态
sudo ./scripts/status.sh

# 实时查看 Shadowbox 日志
sudo docker logs -f shadowbox

# 重启 Shadowbox
sudo docker restart shadowbox

# 查看当前容器
sudo docker ps -a

# 查看镜像架构
sudo docker image inspect localhost/outline/shadowbox:stable \
  --format '{{.Architecture}}'

# 列出 LAN 转发
sudo ./scripts/lan_proxy.sh list
```

`status.sh` 会打印完整 Manager JSON，只在可信终端执行，不要把输出原样公开。

---

## 10. 升级到本项目最新稳定构建

安装器仍使用官方 Outline Server `server-v1.12.3`。从 `v1.12.3-r7` 起，构建主机和 Docker 镜像都使用 Node.js 22 LTS。`v1.12.3-r8` 移除了打包时的 DTrace 模块提示。此前修复包括：

- GitHub tag 压缩包目录名识别；
- Amazon Linux `curl-minimal`/`gnupg2-minimal` 冲突；
- `/opt` 下构建缓存权限；
- Outline Manager 需要的语义化 server version；
- x86_64/ARM64 架构映射。

EC2 原地升级：

```bash
sudo bash -c "$(wget -qO- https://raw.githubusercontent.com/ilovefood2/outline-server-installer/v1.12.3-r8/ec2/bootstrap.sh)" -- --rebuild
```

树莓派从项目目录升级：

```bash
sudo ./install.sh --rebuild --hostname YOUR_PUBLIC_IP_OR_DDNS
```

升级前建议备份 `/opt/outline`。升级后使用新 Manager JSON，并重新分享带有 `POST%20` 的访问链接。

不要直接切换到官方 `master`。`master` 可能包含尚未发布、且尚未与本项目补丁重新适配的变更。

---

## 11. 常见问题与处理

### `tar: Ignoring unknown extended header keyword ... com.apple...`

这是 macOS 打包时附带的扩展属性，Linux 会忽略它。重新使用本项目发布的包即可；当前发布包已去除这些元数据。

### `invalid GOARCH aarch64`

旧版本把 `uname -m` 的 `aarch64` 直接传给 Go。使用 `v1.12.3-r1` 或更新版本，脚本会转换为 Go 接受的 `arm64`。

### `Downloaded release is missing ec2/install.sh`

这是旧版 bootstrap 对 GitHub 压缩包目录名的假设错误。使用 `v1.12.3-r2` 或更新版本。

### `curl-minimal` / `gnupg2-minimal` 冲突

Amazon Linux 2023 已预装最小包。使用 `v1.12.3-r3` 或更新版本；不要使用 `dnf --allowerasing`。

### `/opt/.../.build: Permission denied`

这是旧版 bootstrap 目录由 root 创建、构建却切换到普通用户造成的。使用 `v1.12.3-r4` 或更新版本。

### Manager 中密钥操作按钮空白

旧镜像把 server version 编译成 `server-v1.12.3`，不是合法语义版本，Manager 的控件渲染会失败。使用 `v1.12.3-r5` 并执行 `--rebuild`，然后用新 Manager JSON 重新添加服务器。

### `Node.js 18.x is no longer actively supported`

这条提示来自旧版安装器。Node.js 18 已停止维护，提示后旧脚本会继续执行。从 `v1.12.3-r7` 起，构建主机和新镜像都使用 Node.js 22 LTS。

### `dtrace-provider: Can't resolve './src/build'`

旧版打包时可能尝试加载 Restify 使用的可选 DTrace 模块。Restify 在缺少原生模块时会继续启动。安装正在继续时，可以让它完成。从 `v1.12.3-r8` 起，Shadowbox 打包时会排除这个可选模块。

### `InvalidDefaultArgInFrom`

旧版 Dockerfile 的 `NODE_IMAGE` 没有默认值。新版 Dockerfile 直接使用按摘要固定的多架构 Node.js 镜像。

### 安装一直停在 `Waiting for Outline server to be healthy`

如果日志显示 Prometheus 正在逐个加载旧 WAL segment，说明服务正在恢复历史指标。先等待恢复完成：

```bash
sudo docker logs --tail 50 shadowbox
```

不要为了加速而删除整个 `/opt/outline`，否则会删除访问密钥。只有在确认不需要历史指标且已有备份时，才单独规划清理 Prometheus 数据。

### `Checking host firewall ... BLOCKED`

这表示安装器从本机访问公网地址失败，通常是 AWS Security Group、UFW、路由器端口转发、公网 IP 或上游网络问题。先确认本机监听，再从外部网络测试管理端口和 TCP/UDP 80。

### 客户端不能连接

按顺序检查：

1. 客户端链接是否是 `:80`，并且结尾包含 `&prefix=POST%20`。
2. AWS Security Group/路由器是否放行 TCP/UDP 80。
3. 服务器是否运行：`sudo docker ps`。
4. 客户端是否导入了升级后重新分享的密钥。
5. 客户端是否能访问目标 LAN，需要额外路由或 `lan_proxy.sh`。

---

## 12. 安全与恢复清单

安装完成后建议立即确认：

- [ ] EC2 使用 Elastic IP 或稳定 DNS。
- [ ] Security Group 的 SSH 和管理端口只允许可信来源。
- [ ] TCP/UDP 80 仅向需要使用代理的来源开放，或接受其公开暴露风险。
- [ ] `/opt/outline` 已有离线备份。
- [ ] Manager JSON 没有公开传播。
- [ ] 访问密钥只分享给可信用户。
- [ ] 丢失设备后立即删除/轮换对应访问密钥。
- [ ] 你曾在聊天或日志中暴露过的 Linux/SSH 密码已经修改。

恢复旧状态前先停止 Shadowbox 容器，并确认备份来源可信：

```bash
sudo docker rm -f shadowbox watchtower 2>/dev/null || true
sudo tar -C /opt -xzf /root/outline-backup-YYYYMMDD-HHMMSS.tar.gz
```

恢复后使用项目安装器重新启动容器，并重新确认端口、防火墙和 Manager JSON。

---

## 13. 文件和脚本速查

| 文件/脚本 | 用途 |
|---|---|
| `ec2/bootstrap.sh` | AWS EC2 公共一行 bootstrap |
| `ec2/install.sh` | x86_64 EC2 包装器，默认 API 443 |
| `raspberrypi/install.sh` | ARM64 树莓派包装器 |
| `install.sh` | 通用 ARM64/x86_64 安装器 |
| `scripts/build_image.sh` | 克隆源码、应用补丁、构建镜像 |
| `scripts/apply_outline_patches.sh` | 应用固定版本补丁 |
| `scripts/install_server.sh` | 生成证书、配置、容器和 Manager JSON |
| `scripts/setup_lan_access.sh` | 配置 Pi LAN 访问辅助设置 |
| `scripts/lan_proxy.sh` | 为手机转发指定 LAN 服务 |
| `scripts/status.sh` | 查看容器、配置和运行状态 |
| `scripts/uninstall.sh` | 删除容器；可选择删除状态和镜像 |
| `scripts/test.sh` | 执行 Bash、Go、TypeScript 补丁验证 |

项目地址：
https://github.com/ilovefood2/outline-server-installer
