## 做了什么

<!-- 一句话说明改动。 -->

## 检查

- [ ] 没有主机 IP、token、私钥、网关网络真名、备份桶名
- [ ] `bash -n deploy.sh`、`bash -n scripts/aicc-wizard.sh`
- [ ] `docker compose -f compose.yaml -f compose.gateway.yaml config --quiet`
- [ ] 如果改了部署配置，确认发布清单、`AICC_WEB_IMAGE` 注入、runbook 和主机状态记录一致
- [ ] 涉及网关的改动，附回归结果（其他站点）
