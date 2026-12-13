# 项目状态

## 2026-12-13

- `ops-infra` / `svc-platform` 建立（public）。
- 首个镜像：`ghcr.io/cuhksz-aicc/svc-platform-web:v0.1.0@sha256:03a13cf6e05f508905faebb0e94615d3af403894dc3310d2c6e3d2932cd07d15`（build-image run `49096603915`）。
- `ops-infra` CI 通过（bash / compose / Caddy 校验）。
- 两个仓库 `main-protection` ruleset 已开（require PR + `check`/`build`、0 approvals、admin bypass）；secret scanning + push protection + Dependabot security updates 已开。Dependabot 只跟 actions；镜像 digest 由 Renovate 或手工更新。
- 未部署：等待 Day 0（同机/异机、GHCR 实测）与入口（DNS + 网关 `server` 块）。
- 下一步：P1-0 / P1-1。
