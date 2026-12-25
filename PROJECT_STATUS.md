# 项目状态

## 2026-12-25

- 部署告警降噪：`deploy.sh` 拉取发布清单默认最多尝试 4 次（2/4/8 秒退避）；部署连续失败达到 `DEPLOY_FAILURE_THRESHOLD`（默认 3）时只在跨过阈值时 ping 一次 `/fail`，成功收敛后清零计数并 ping 成功。针对 12-25 上午 `raw.githubusercontent.com` 间歇 503 造成的 `AICC-deploy` down/up 抖动。

## 2026-12-18

- 站点 v1 首个镜像：`ghcr.io/cuhksz-aicc/svc-platform-web:v0.2.0@sha256:fdb6126229d4d7959021ff0369a909425a19e0268fc393ab7c896e759941a169`（build-image run `50221897634`，commit `35f92aa`）；同日补第一条动态日期/主题后以 `v0.2.1` 取代，未进 compose。
- 站点 v1 部署镜像：`ghcr.io/cuhksz-aicc/svc-platform-web:v0.2.1@sha256:cb0d5babdd9334abbb524c4bc704f0fda3e8c999dc3297e2de641577132e429c`（build-image run `50225254296`，commit `008c1be`）；`compose.yaml` 已切到该 digest。上一版镜像：`v0.2.0@sha256:fdb6126229d4d7959021ff0369a909425a19e0268fc393ab7c896e759941a169`；main 原固定：`v0.1.2@sha256:1e8391246c2eb5ba5f642b1efefacfc0ad4ea383b5657581ce14e123e76ffcca`。
- `svc-platform-web` package 已设为 public（2026-12-18）；本机匿名 manifest 已核对 `v0.2.1`（digest `sha256:cb0d5babdd9334abbb524c4bc704f0fda3e8c999dc3297e2de641577132e429c`）。
- Day 0（2026-12-18 完成）：同机部署拓扑确认；ufw 基线（默认拒绝入站，仅开放必要端口）；GHCR 连续 3 次匿名拉取成功（7.07 / 2.42 / 3.23 秒）；`/opt/aicc`、`/etc/aicc` 就绪。
- 入口（2026-12-18 完成）：AICC 以同机拓扑接入共享网关；`https://aicc.cuhk.edu.cn/healthz` 返回 `ok`，`/` 200 带 `X-AICC-Site: p1`，`/nope` 404，HTTP 308；证书 SNI `*.cuhk.edu.cn`；现有共享站点（含 `/tideclub/`）回归通过。
- 部署 timer（2026-12-18）：`aicc-deploy.timer` 启用；16:39:18 首次自动触发成功（`aicc-deploy.service` `Result=success`，日志 `deployed … cb0d5bab…`），此后每 5 分钟收敛。
- 发布清单迁移（2026-12-18，主机验证通过）：站点生产指针改为 `svc-platform/release/web-image` 的 digest；本仓库 `deploy.sh` 读取并校验清单，按镜像 ID 收敛，记录当前/上一版。主机日志从 21:06:14 起出现 `using release manifest:`，成功部署 `sha256:cb0d5bab…`；`/opt/aicc/state/web-image.current` 内容一致。本 PR 删除 `compose.yaml` 的迁移兜底。
- 回滚演练（2026-12-18）：PR #11 把 `compose.yaml` 临时切回上一版 `v0.2.0@sha256:fdb6126229d4d7959021ff0369a909425a19e0268fc393ab7c896e759941a169`；合并后 `aicc-deploy.timer` 于 16:54:19 触发、16:54:33 收敛成功（合并到收敛 2 分 37 秒）。旧版验收：`/healthz` ok、`/` 200 带 `X-AICC-Site: p1`、`/nope` 404、HTTP 308；首页为 v0.2.0 的「具体日期与主题另行公布」文案。随后 PR #12 切回 `v0.2.1@sha256:cb0d5babdd9334abbb524c4bc704f0fda3e8c999dc3297e2de641577132e429c`：16:55:42 合并，`aicc-deploy.timer` 16:59:19 触发、16:59:30 收敛成功（合并到恢复 3 分 48 秒）。恢复后 `/healthz` ok、`/` 200 带 `X-AICC-Site: p1`、`/nope` 404、HTTP 308，首页恢复 v0.2.1 文案；`sai-net` 200、`/tideclub/` 302→`/tideclub/project/` 200 回归通过。
- 监控告警（2026-12-18 完成）：healthchecks.io 心跳 + 主机侧脚本覆盖站点存活（5 分钟）、证书到期（每日）、磁盘 80%（每日）和部署收敛（每次 timer）；告警邮件测试已收到。站点仅校园网可达，外部 UptimeRobot 无法解析内网 DNS，未采用。
- 运维文档（2026-12-18）：迁移前发布/回滚按手工 digest PR 流程（Renovate App 未安装）；随后改为发布清单流程。AICC 网关 server 块纳入本仓库 `gateway/`，恢复步骤见 `runbook.md`；主机配置列入内部 P2 备份范围。
- 加固（2026-12-18）：`deploy.sh` 改用 EXIT trap（显式退出/超时也 ping `/fail`），`git pull` 加 120s 超时，`aicc-deploy.service` `TimeoutStartSec=900`；healthchecks `AICC-deploy` 周期改为 1 小时 / 宽限 1 小时；CI 加 ShellCheck；删除未安装的 `renovate.json`；两个公开仓库的 GitHub Actions 固定到 SHA 并启用 `sha_pinning_required`。

## 2026-12-13

- `ops-infra` / `svc-platform` 建立（public）。
- 首个镜像：`ghcr.io/cuhksz-aicc/svc-platform-web:v0.1.0@sha256:03a13cf6e05f508905faebb0e94615d3af403894dc3310d2c6e3d2932cd07d15`（build-image run `49096603915`）。
- 第二个镜像（多页静态站）：`v0.1.1@sha256:951d9e4072d8c0976f0413e97e645c05e15b4a6dd4f044dce71547742a14df6b`；`compose.yaml` 已切到该 digest。
- 第三个镜像（actions 升级后重建）：`v0.1.2@sha256:1e8391246c2eb5ba5f642b1efefacfc0ad4ea383b5657581ce14e123e76ffcca`；`compose.yaml` 已切到该 digest。
- `ops-infra` CI 通过（bash / compose / Caddy 校验）。
- 两个仓库 `main-protection` ruleset 已开（require PR + `check`/`build`、0 approvals、admin bypass）；secret scanning + push protection + Dependabot security updates 已开。Dependabot 只跟 actions；镜像 digest 手工更新（Renovate App 未安装）。
- 未部署：等待 Day 0（同机/异机、GHCR 实测）与入口（DNS + 网关 `server` 块）。
- 下一步：P1-0 / P1-1。
