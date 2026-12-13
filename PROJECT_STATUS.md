# 项目状态

## 2026-12-13

- `ops-infra` / `svc-platform` 建立（public）。
- 首个镜像：`ghcr.io/cuhksz-aicc/svc-platform-web:v0.1.0@sha256:03a13cf6e05f508905faebb0e94615d3af403894dc3310d2c6e3d2932cd07d15`（build-image run `49096603915`）。
- 第二个镜像（多页静态站）：`v0.1.1@sha256:951d9e4072d8c0976f0413e97e645c05e15b4a6dd4f044dce71547742a14df6b`；`compose.yaml` 已切到该 digest。
- 第三个镜像（actions 升级后重建）：`v0.1.2@sha256:1e8391246c2eb5ba5f642b1efefacfc0ad4ea383b5657581ce14e123e76ffcca`；`compose.yaml` 已切到该 digest。
- `ops-infra` CI 通过（bash / compose / Caddy 校验）。
- 两个仓库 `main-protection` ruleset 已开（require PR + `check`/`build`、0 approvals、admin bypass）；secret scanning + push protection + Dependabot security updates 已开。Dependabot 只跟 actions；镜像 digest 由 Renovate 或手工更新。
- 未部署：等待 Day 0（同机/异机、GHCR 实测）与入口（DNS + 网关 `server` 块）。
- 下一步：P1-0 / P1-1。
