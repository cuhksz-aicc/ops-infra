# Runbook（通用）

> 主机特定值（IP/SSH/网关网络名/备份桶/告警收件人）不在本仓库；见组织内部 `org-internal/docs/ops/`。

## 部署

timer 每 5 分钟执行：`git pull --ff-only` → `compose pull` → `up -d --wait` → digest 收敛 → healthchecks ping。

另有 `aicc-site.timer`（每 5 分钟）、`aicc-cert.timer`（每天）、`aicc-disk.timer`（每天）分别执行 `scripts/check-site.sh`、`check-cert.sh`、`check-disk.sh`，各自 ping 单独的 healthchecks 检查。

手动触发：

```bash
sudo systemctl start aicc-deploy.service
sudo journalctl -u aicc-deploy.service -n 100 --no-pager
```

只看计划（不 pull、不 up）：

```bash
bash /opt/aicc/current/deploy.sh --dry-run
```

临时切拓扑（排障）：

```bash
bash /opt/aicc/current/deploy.sh --topology local
```

## 发布（手工 digest）

当前未安装 Renovate App；`compose.yaml` 的 image digest 必须手工更新。

1. `svc-platform` 合入 PR 后打 tag `vX.Y.Z`，等 `build-image` 成功，记录 GHCR digest。
2. 在 `ops-infra` 开 PR：把 `compose.yaml` 的 image 改成新版本 `tag@sha256:...`；在 `PROJECT_STATUS.md` 记录当前/上一版 digest。
3. PR 的 `check` 通过后合并。合并即批准部署。
4. `aicc-deploy.timer` 在 5 分钟内应用；验收 `/healthz`、`/` 的 `X-AICC-Site`、`/nope` 404，必要时回归 `sai-net.cuhk.edu.cn` 和 `/tideclub/`。

没有自动回退：发布失败时 `deploy.sh` 会 ping `/fail`，需要人工按下一节切回上一版 digest。

## 回滚

1. 从 `PROJECT_STATUS.md` 找上一版 digest（或 `git -C /opt/aicc/current log -p -- compose.yaml` 查历史）。
2. 在 `ops-infra` 新建分支，把 `compose.yaml` 的 image 改回上一版 digest（或 revert 上一次 digest commit），开 PR；等 `check` 通过后合并。不要直接 push `main`（admin bypass 只用于事故）。
3. `aicc-deploy.timer` 下一次运行自动应用；或维护者手动 `sudo systemctl start aicc-deploy.service`。
4. 验收 `/healthz`、`/` 的 `X-AICC-Site`、`/nope` 404；需要时回归 `sai-net.cuhk.edu.cn` 与 `/tideclub/`。

当前没有自动回退。数据库上线后，回滚前先看迁移是否向后兼容。

## 入口

- **同机**：容器接 `GATEWAY_NETWORK`，别名 `aicc-frontend`；网关 upstream 是 `aicc-frontend:80`。
- **异机**：网关反代到 `${VM_PRIVATE_IP}:${WEB_PORT}`；防火墙只放网关 IP。
- 验收：`curl -I https://aicc.cuhk.edu.cn/` 看 `X-AICC-Site`；`openssl s_client -servername aicc.cuhk.edu.cn -connect aicc.cuhk.edu.cn:443` 看证书。

## 证书

- TLS 证书由共享网关管理；AICC 不持有证书与私钥，也不自动续期。
- 续期/更换由网关 owner 按变更流程执行；变更后回归现有站点与 AICC（SNI、到期日、`/healthz`、`/` 响应头）。
- AICC 侧验收：

```bash
openssl s_client -servername aicc.cuhk.edu.cn -connect aicc.cuhk.edu.cn:443 </dev/null 2>/dev/null \
  | openssl x509 -noout -subject -dates
```

- AICC-cert 主机脚本每天检查，证书剩余不足 14 天时 ping `/fail`，由 healthchecks 告警；收到后提前联系网关 owner。

## 常见故障

| 现象 | 先看什么 |
| --- | --- |
| `git pull` 失败 | `/opt/aicc/current` 是否有本地改动；`git status` |
| `compose pull` 失败 | GHCR 可达性/限流；重试或换 ACR/TCR |
| `digest not converged` | `docker compose ps`；compose 文件路径与 `.env` |
| healthcheck 失败 | `docker compose logs web`；`caddy validate` |
| 证书/SNI 不对 | 网关 `server` 块或 DNS；不在本仓库修 |

## 监控

- 部署收敛：成功 ping `HEALTHCHECK_URL`，失败（含 GHCR 拉取失败、digest 不收敛、超时或显式退出）ping `${HEALTHCHECK_URL%/}/fail`；`AICC-deploy` 周期 1 小时 / 宽限 1 小时，约 2 小时没有 ping 由 healthchecks.io 告警。
- 站点存活：站点仅校园网可达，外部 UptimeRobot 解析不到内网 DNS；`scripts/check-site.sh` 每 5 分钟 curl `https://aicc.cuhk.edu.cn/healthz`（200 且 body `ok`），异常 ping `${SITE_HEALTHCHECK_URL%/}/fail`。
- 磁盘：`/` 使用率 ≥ `DISK_THRESHOLD`（默认 80）时 `scripts/check-disk.sh` ping `${DISK_HEALTHCHECK_URL%/}/fail`，否则 ping 成功。
- 证书到期：`scripts/check-cert.sh` 每天读取 `aicc.cuhk.edu.cn:443` 的证书，剩余天数 < `CERT_MIN_DAYS`（默认 14）时 ping `${CERT_HEALTHCHECK_URL%/}/fail`。
- 真实 ping URL 只放主机 `/etc/aicc/.env`（root 600）；不写进本仓库。

## 镜像保留

- 保留：`compose.yaml` 当前引用的 digest、上一版 digest、所有 semver tag。
- 不删：当前 + 上一版；先确认没有回滚依赖。
- 清理：先手工在 GHCR 页面或 `gh api` 删旧版本；暂不启用自动删除 workflow。
- 每次升级在 `PROJECT_STATUS.md` 记下当前/上一版 digest。

## 网关变更（共享爆炸半径）

1. 备份网关配置。
2. 只加 `aicc.cuhk.edu.cn` 的 `server` 块，不动其他块。
3. `docker exec <gateway> nginx -t` 通过再 `nginx -s reload`。
4. 回归 3–5 个现有站点 + AICC。
5. 失败立即恢复备份并 reload。

## AICC 网关 server 块

`gateway/aicc.cuhk.edu.cn.conf` 是本仓库保存的 AICC `server` 块源码。共享网关把 `/etc/aicc/gateway` 只读挂载到 `/etc/nginx/aicc`，并在 `http {}` 中 `include /etc/nginx/aicc/*.conf`。这个文件不由 `aicc-deploy.timer` 自动同步。

恢复 / 更新：

```bash
sudo install -d -m 0755 /etc/aicc/gateway
sudo install -m 0644 /opt/aicc/current/gateway/aicc.cuhk.edu.cn.conf /etc/aicc/gateway/aicc.cuhk.edu.cn.conf
sudo docker exec <gateway> nginx -t
sudo docker exec <gateway> nginx -s reload
```

`<gateway>` 是共享网关容器（实际值见内部 runbook）。`nginx -t` 不通过时不要 reload；如果容器内的临时目录/pid 权限与预检环境不同，按 IUIN 网关的预检流程使用与运行容器一致的 tmpfs/uid。不要改网关的其他 `server` 块。变更后回归 `sai-net.cuhk.edu.cn`、`/tideclub/` 与 AICC，步骤见 `gateway/README.md`。
