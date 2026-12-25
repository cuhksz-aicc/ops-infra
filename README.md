# ops-infra

AICC 网站的部署与运维配置（P1：静态站 + 部署回路）。

- 站点源码：[`cuhksz-aicc/svc-platform`](https://github.com/cuhksz-aicc/svc-platform)
- 决策与执行清单：在组织内部仓库 `cuhksz-aicc/org-internal`（private）的 `docs/adr/0003-*` 与 `docs/ops/p1-plan.md`。

## 边界

本仓库 **public**，只放已决定的部署配置与通用 runbook。**不放**：

- 主机 IP / SSH 端口 / 网关网络真名 / 备份桶 / 告警收件人 / 事故日志（放 `org-internal/docs/ops/`）
- token、密码、私钥

真实值放主机 `/etc/aicc/.env`（root 600）；本仓库只放 `.env.example` 占位。

## 文件

| 文件 | 用途 |
| --- | --- |
| `compose.yaml` | 基础：单个 `web` 容器（Caddy + 静态产物），healthcheck，不发布端口；image 由 `deploy.sh` 从发布清单注入 `AICC_WEB_IMAGE`，手工运行时必须提供该变量 |
| `compose.local.yaml` | 本机验收：只绑 `127.0.0.1:${WEB_PORT}` |
| `compose.gateway.yaml` | 同机网关：加 external 网络与 `aicc-frontend` 别名 |
| `compose.remote.yaml` | 异机网关：绑定 `${VM_PRIVATE_IP}:${WEB_PORT}`，供网关反代 |
| `Caddyfile` | 静态站、安全头、`/healthz`、`X-AICC-Site` |
| `gateway/aicc.cuhk.edu.cn.conf` | AICC 在共享网关上的 `server` 块（include + 只读挂载）；恢复步骤见 `gateway/README.md` |
| `deploy.sh` | 读取并校验 `svc-platform` 发布清单（失败重试+退避）→ git pull → compose pull → up --wait → 镜像 ID 收敛 → 记录当前/上一版 → healthchecks ping |
| `scripts/check-disk.sh` | 每日磁盘使用率检查，按阈值 ping healthchecks 成功或 `/fail` |
| `scripts/check-site.sh` | 每 5 分钟检查 `/healthz`（200 且 body `ok`），ping healthchecks |
| `scripts/check-cert.sh` | 每日检查证书剩余天数，低于 `CERT_MIN_DAYS` 时 ping `/fail` |
| `scripts/aicc-wizard.sh` | 8 阶段上线向导 |
| `systemd/` | 每 5 分钟触发 deploy 与站点检查；每天触发磁盘与证书检查 |
| `.env.example` | 真实值的占位清单 |

## 首次部署

```bash
sudo mkdir -p /opt/aicc /etc/aicc
sudo git clone https://github.com/cuhksz-aicc/ops-infra.git /opt/aicc/current
sudo cp /opt/aicc/current/.env.example /etc/aicc/.env
sudo chmod 600 /etc/aicc/.env
# 编辑 /etc/aicc/.env：WEB_PORT、TOPOLOGY、GATEWAY_NETWORK / VM_PRIVATE_IP
# 站点镜像由 svc-platform 的 release/web-image（digest）控制
sudo cp /opt/aicc/current/systemd/aicc-*.* /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now aicc-deploy.timer aicc-site.timer aicc-disk.timer aicc-cert.timer
```

本机验收（不接网关）：

```bash
cd /opt/aicc/current
sudo env TOPOLOGY=local bash deploy.sh
curl -H "Host: aicc.cuhk.edu.cn" http://127.0.0.1:18081/healthz
```

## 上线向导

在 VM 上跑：

```bash
sudo bash /opt/aicc/current/scripts/aicc-wizard.sh
```

8 个阶段：监控账号 → Day 0 只读核查 → 目录/仓库/systemd → 本机验收 → DNS/网关 → 公开切换 → 告警测试 → 交接。可重复运行；`/etc/aicc/.env` 已有值会作为默认值。

只看部署计划（不 pull、不 up）：

```bash
ENV_FILE=/etc/aicc/.env bash /opt/aicc/current/deploy.sh --dry-run
```

## 监控

- 部署收敛：`deploy.sh` 读取发布清单时默认最多尝试 4 次（退避 2/4/8 秒）；任一步骤失败都会累计连续失败次数，连续达到 `DEPLOY_FAILURE_THRESHOLD`（默认 3）时只 ping 一次 `${HEALTHCHECK_URL%/}/fail`，成功收敛后清零并 ping `HEALTHCHECK_URL`。healthchecks 周期 1 小时 / 宽限 1 小时，连续约 2 小时没 ping 告警。
- 站点存活：站点仅校园网可达，UptimeRobot 等外部服务解析不到内网 DNS。`aicc-site.timer` 每 5 分钟运行 `scripts/check-site.sh`（`curl https://aicc.cuhk.edu.cn/healthz`，要求 HTTP 200 且 body 为 `ok`）；`/` 不可达或内容不对时 ping `${SITE_HEALTHCHECK_URL%/}/fail`，否则 ping 成功。
- 证书：`aicc-cert.timer` 每天运行 `scripts/check-cert.sh`；证书剩余天数 < `CERT_MIN_DAYS`（默认 14）或读不到证书时 ping `${CERT_HEALTHCHECK_URL%/}/fail`，否则 ping 成功。
- 磁盘：`aicc-disk.timer` 每天运行 `scripts/check-disk.sh`；`/` 使用率 ≥ `DISK_THRESHOLD`（默认 80）时 ping `${DISK_HEALTHCHECK_URL%/}/fail`，否则 ping 成功。
- 四个 healthchecks ping URL 的真实值只放 `/etc/aicc/.env`（root 600）：`HEALTHCHECK_URL`（部署收敛）、`SITE_HEALTHCHECK_URL`（站点）、`DISK_HEALTHCHECK_URL`（磁盘）、`CERT_HEALTHCHECK_URL`（证书），不要混用。

## 回滚

正常回滚由站点仓库把 `release/web-image` 改回上一版 digest；合并后 timer 下一次运行自动应用。需要主机侧紧急固定镜像时，使用 `runbook.md` 的 `RELEASE_IMAGE_OVERRIDE_FILE`。数据库上线后，回滚前先看迁移是否向后兼容。

## License

TBD；许可证决定见组织内部记录（backlog #2）。在许可证决定前，不要把本仓库内容当开源代码复用。
