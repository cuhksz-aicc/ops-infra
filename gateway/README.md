# AICC gateway server block

本目录保存 AICC 在共享 IUIN Nginx 网关上的 `server` 块源码。

- 运行副本：`/etc/aicc/gateway/aicc.cuhk.edu.cn.conf`（root:root 0644）。
- 共享网关把 `/etc/aicc/gateway` 只读挂载到 `/etc/nginx/aicc`，并在 `http {}` 中 `include /etc/nginx/aicc/*.conf`。
- 这个文件**不**由 `aicc-deploy.timer` 自动同步；改了 server 块要按下面步骤手动安装并 reload。
- 本目录不放主机 IP、SSH、网关网络真名、备份桶、告警收件人或凭据。

## 恢复 / 更新

```bash
sudo install -d -m 0755 /etc/aicc/gateway
sudo install -m 0644 /opt/aicc/current/gateway/aicc.cuhk.edu.cn.conf /etc/aicc/gateway/aicc.cuhk.edu.cn.conf
sudo docker exec <gateway> nginx -t
sudo docker exec <gateway> nginx -s reload
```

`<gateway>` 是共享网关容器，实际容器名见内部 runbook。`nginx -t` 不通过时不要 reload；如果容器内的临时目录/pid 权限与预检环境不同，按 IUIN 网关的预检流程使用与运行容器一致的 tmpfs/uid。不要修改网关的其他 `server` 块。

变更后回归：

- `https://sai-net.cuhk.edu.cn/` 返回 200；
- `https://sai-net.cuhk.edu.cn/tideclub/` 302 到 `/tideclub/project/`，目标返回 200；
- `https://aicc.cuhk.edu.cn/healthz` 返回 `ok`；
- `https://aicc.cuhk.edu.cn/` 返回 200 且带 `X-AICC-Site: p1`，`/nope` 404。
