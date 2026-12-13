## 做了什么

<!-- 一句话说明改动。 -->

## 检查

- [ ] 没有主机 IP、token、私钥、网关网络真名、备份桶名
- [ ] `bash -n deploy.sh`、`bash -n scripts/aicc-wizard.sh`
- [ ] `docker compose -f compose.yaml -f compose.gateway.yaml config --quiet`
- [ ] 如果改了镜像引用，确认 digest 与 `PROJECT_STATUS.md` 一致
- [ ] 涉及网关的改动，附回归结果（其他站点）
