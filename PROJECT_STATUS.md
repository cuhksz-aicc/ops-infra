# 项目状态

## 2026-12-18

- 站点 v1 首个镜像：`ghcr.io/cuhksz-aicc/svc-platform-web:v0.2.0@sha256:fdb6126229d4d7959021ff0369a909425a19e0268fc393ab7c896e759941a169`（build-image run `50221897634`，commit `35f92aa`）；同日补第一条动态日期/主题后以 `v0.2.1` 取代，未进 compose。
- 站点 v1 部署镜像：`ghcr.io/cuhksz-aicc/svc-platform-web:v0.2.1@sha256:cb0d5babdd9334abbb524c4bc704f0fda3e8c999dc3297e2de641577132e429c`（build-image run `50225254296`，commit `008c1be`）；`compose.yaml` 已切到该 digest。上一版镜像：`v0.2.0@sha256:fdb6126229d4d7959021ff0369a909425a19e0268fc393ab7c896e759941a169`；main 原固定：`v0.1.2@sha256:1e8391246c2eb5ba5f642b1efefacfc0ad4ea383b5657581ce14e123e76ffcca`。
- `svc-platform-web` package 已设为 public（2026-12-18）；本机匿名 manifest 已核对 `v0.2.1`（digest `sha256:cb0d5babdd9334abbb524c4bc704f0fda3e8c999dc3297e2de641577132e429c`）；VM Day 0 仍需做连续 3 次匿名拉取。
- 回滚演练（2026-12-18）：`compose.yaml` 临时切回上一版 `v0.2.0@sha256:fdb6126229d4d7959021ff0369a909425a19e0268fc393ab7c896e759941a169`，验证部署 timer 自动收敛到上一版；随后另开 PR 切回 `v0.2.1`，结果与耗时见后续记录。

## 2026-12-13

- `ops-infra` / `svc-platform` 建立（public）。
- 首个镜像：`ghcr.io/cuhksz-aicc/svc-platform-web:v0.1.0@sha256:03a13cf6e05f508905faebb0e94615d3af403894dc3310d2c6e3d2932cd07d15`（build-image run `49096603915`）。
- 第二个镜像（多页静态站）：`v0.1.1@sha256:951d9e4072d8c0976f0413e97e645c05e15b4a6dd4f044dce71547742a14df6b`；`compose.yaml` 已切到该 digest。
- 第三个镜像（actions 升级后重建）：`v0.1.2@sha256:1e8391246c2eb5ba5f642b1efefacfc0ad4ea383b5657581ce14e123e76ffcca`；`compose.yaml` 已切到该 digest。
- `ops-infra` CI 通过（bash / compose / Caddy 校验）。
- 两个仓库 `main-protection` ruleset 已开（require PR + `check`/`build`、0 approvals、admin bypass）；secret scanning + push protection + Dependabot security updates 已开。Dependabot 只跟 actions；镜像 digest 由 Renovate 或手工更新。
- 未部署：等待 Day 0（同机/异机、GHCR 实测）与入口（DNS + 网关 `server` 块）。
- 下一步：P1-0 / P1-1。
