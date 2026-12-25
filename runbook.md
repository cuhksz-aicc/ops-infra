# Runbook（通用）

> 主机特定值（IP/SSH/网关网络名/备份桶/告警收件人）不在本仓库；见组织内部 `org-internal/docs/ops/`。

## 部署

timer 每 5 分钟执行：读取/校验 `svc-platform` 发布清单（默认最多 4 次、2/4/8 秒退避）→ `git pull --ff-only` → `compose pull` → `up -d --wait` → 镜像 ID 收敛 → 记录当前/上一版镜像 → healthchecks ping。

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

## 发布（svc-platform 发布清单）

本仓库的部署控制面不参与日常内容/代码发布。站点生产指针在 [`svc-platform/release/web-image`](https://github.com/cuhksz-aicc/svc-platform/blob/main/release/README.md)，只包含一行 digest。

1. 站点维护者在 `svc-platform` 合并内容/代码 PR 后打 `vX.Y.Z` tag；`build-image` 成功并推送镜像。
2. 站点维护者把 `release/web-image` 更新为该镜像的 digest，开 PR 并自行合并。
3. `aicc-deploy.timer` 在 5 分钟内读取清单、按 digest 拉取并上线；验收 `/healthz`、`/` 的 `X-AICC-Site`、`/nope` 404，必要时回归 `sai-net.cuhk.edu.cn` 和 `/tideclub/`。

`deploy.sh` 先校验清单必须是 `ghcr.io/cuhksz-aicc/svc-platform-web@sha256:<64位十六进制>`；读取、格式或镜像任一失败都会保持当前容器并 ping `/fail`。

成功部署后，主机记录：

- `/opt/aicc/state/web-image.current`：最近一次成功部署的 digest；
- `/opt/aicc/state/web-image.previous`：上一次成功部署的 digest。

没有自动回退：发布失败时 `deploy.sh` 会 ping `/fail`，需要人工按下一节处理。

## 回滚

### 正常回滚

1. 从站点仓库 `release/web-image` 的 Git 历史找上一版 digest；主机侧可从 `/opt/aicc/state/web-image.previous` 对照。
2. 站点维护者把 `release/web-image` 改回上一版 digest，开 PR 并合并。
3. `aicc-deploy.timer` 下一次运行自动应用；或维护者手动 `sudo systemctl start aicc-deploy.service`。
4. 验收 `/healthz`、`/` 的 `X-AICC-Site`、`/nope` 404；需要时回归 `sai-net.cuhk.edu.cn` 与 `/tideclub/`。

### 主机侧紧急固定

需要绕过站点仓库立即固定某个 digest 时，在主机写入 root-owned 覆盖文件：

```bash
printf '%s\n' 'ghcr.io/cuhksz-aicc/svc-platform-web@sha256:<digest>' \
  | sudo tee /etc/aicc/web-image.override >/dev/null
sudo chmod 600 /etc/aicc/web-image.override
sudo systemctl start aicc-deploy.service
```

`deploy.sh` 只要发现 `/etc/aicc/web-image.override` 就使用它，并跳过远程发布清单；文件为空、多行或格式不合法会直接失败。恢复自动跟随时删除该文件：

```bash
sudo rm -f /etc/aicc/web-image.override
```

需要暂停自动部署时停 timer，恢复时重新启动：

```bash
sudo systemctl stop aicc-deploy.timer
sudo systemctl start aicc-deploy.timer
```

`compose.yaml` 要求 `AICC_WEB_IMAGE`；`deploy.sh` 从清单或覆盖文件取得 digest 并注入。直接运行 compose 时需要显式提供该变量。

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
| 发布清单读取/校验失败 | 查看 `MANIFEST_MAX_ATTEMPTS` 重试日志；核对 `RELEASE_MANIFEST_URL`、仓库 `release/web-image` 是否为单行 digest |
| 主机覆盖文件失败 | `/etc/aicc/web-image.override` 是否为空/多行/格式错误 |
| `compose pull` 失败 | GHCR 可达性/限流；重试或换 ACR/TCR |
| `image not converged` | `docker compose ps`；`AICC_WEB_IMAGE`、GHCR digest 与本地镜像 ID |
| healthcheck 失败 | `docker compose logs web`；`caddy validate` |
| 证书/SNI 不对 | 网关 `server` 块或 DNS；不在本仓库修 |

## 监控

- 部署收敛：发布清单拉取默认最多尝试 `MANIFEST_MAX_ATTEMPTS=4` 次，按 `MANIFEST_RETRY_BASE_SECONDS=2` 做 2/4/8 秒退避；任一步骤失败累计连续失败次数，达到 `DEPLOY_FAILURE_THRESHOLD=3` 时只 ping 一次 `${HEALTHCHECK_URL%/}/fail`，超过阈值不重复 ping；成功收敛后清零计数并 ping `HEALTHCHECK_URL`。`AICC-deploy` 周期 1 小时 / 宽限 1 小时，约 2 小时没有 ping 由 healthchecks.io 告警。
- 站点存活：站点仅校园网可达，外部 UptimeRobot 解析不到内网 DNS；`scripts/check-site.sh` 每 5 分钟 curl `https://aicc.cuhk.edu.cn/healthz`（200 且 body `ok`），异常 ping `${SITE_HEALTHCHECK_URL%/}/fail`。
- 磁盘：`/` 使用率 ≥ `DISK_THRESHOLD`（默认 80）时 `scripts/check-disk.sh` ping `${DISK_HEALTHCHECK_URL%/}/fail`，否则 ping 成功。
- 证书到期：`scripts/check-cert.sh` 每天读取 `aicc.cuhk.edu.cn:443` 的证书，剩余天数 < `CERT_MIN_DAYS`（默认 14）时 ping `${CERT_HEALTHCHECK_URL%/}/fail`。
- 真实 ping URL 只放主机 `/etc/aicc/.env`（root 600）；不写进本仓库。

## 镜像保留

- 保留：当前发布清单 digest、主机 `/opt/aicc/state/web-image.previous`、所有 semver tag。
- 不删：当前 + 上一版；先确认没有回滚依赖。
- 清理：先手工在 GHCR 页面或 `gh api` 删旧版本；暂不启用自动删除 workflow。
- 发布清单的 Git 历史和主机状态文件共同保留当前/上一版记录。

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
