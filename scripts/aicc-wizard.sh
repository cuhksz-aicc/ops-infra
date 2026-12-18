#!/usr/bin/env bash
#
# AICC 网站 P1 上线向导。在 AICC 的部署 VM 上以 root 运行：
#
#   sudo bash scripts/aicc-wizard.sh
#
# 可重复运行：/etc/aicc/.env 里已有的值会作为默认值。浏览器步骤会尝试打开，
# 打不开时会把 URL 打印出来，复制到自己的电脑上打开即可。
#
# Everything above the "STAGES" marker is the wizard library: do not hand-edit
# it. Author the per-step stages below the marker.

set -euo pipefail

# ──────────────────────────────────────────────────────────────────────────
# Wizard library: delightful, consistent UX, identical across every wizard.
# ──────────────────────────────────────────────────────────────────────────

if [[ -t 1 ]] && command -v tput >/dev/null 2>&1 && [[ "$(tput colors 2>/dev/null || echo 0)" -ge 8 ]]; then
  BOLD=$(tput bold); DIM=$(tput dim); RESET=$(tput sgr0)
  BLUE=$(tput setaf 4); GREEN=$(tput setaf 2); YELLOW=$(tput setaf 3)
else
  BOLD=""; DIM=""; RESET=""; BLUE=""; GREEN=""; YELLOW=""
fi

# Author sets this at the top of the stages section.
TOTAL_STAGES=0

_STAGE_INDEX=0
ENV_FILE="${ENV_FILE:-.env}"
WRITTEN_ENV=()    # KEYs written to ENV_FILE this run
WRITTEN_SECRET=() # secret NAMEs set this run
SKIPPED=()        # things we couldn't do (e.g. gh missing)

# _clear wipes the terminal so only the current step is on screen. No-op when
# output isn't a terminal, so piped logs stay readable.
_clear() {
  [[ -t 1 ]] || return 0
  if command -v tput >/dev/null 2>&1 && tput clear 2>/dev/null; then return 0; fi
  printf '\033[2J\033[3J\033[H'
}

# banner "Title" shows the opening frame: what this wizard does.
banner() {
  _clear
  printf '\n%s%s  %s%s\n' "$BOLD" "$BLUE" "$1" "$RESET"
  printf '%s  %s stages%s\n\n' "$DIM" "$TOTAL_STAGES" "$RESET"
  printf '%s  You drive the browser; this wizard tells you exactly what to do and\n' "$DIM"
  printf '  captures the values you copy back. Stop any time with Ctrl-C and re-run\n'
  printf '  later, since it remembers values already saved.%s\n' "$RESET"
  pause "Ready to start?"
}

# stage "Name" clears the screen, then announces a stage and shows progress.
# Clearing keeps only the current step on screen.
stage() {
  _clear
  _STAGE_INDEX=$((_STAGE_INDEX + 1))
  printf '\n%s%s▸ Stage %s/%s · %s%s\n' \
    "$BOLD" "$BLUE" "$_STAGE_INDEX" "$TOTAL_STAGES" "$1" "$RESET"
}

# say "..." prints a plain instruction line.
say()  { printf '  %s\n' "$1"; }
# step "..." is a numbered-feeling action the human takes in the browser.
step() { printf '  %s•%s %s\n' "$BLUE" "$RESET" "$1"; }
note() { printf '  %s%s%s\n' "$DIM" "$1" "$RESET"; }
warn() { printf '  %s⚠ %s%s\n' "$YELLOW" "$1" "$RESET"; }

# open_url URL opens it in the human's browser, cross-platform incl. WSL.
open_url() {
  local url="$1"
  printf '  %s↗ opening%s %s\n' "$GREEN" "$RESET" "$url"
  { if   command -v wslview     >/dev/null 2>&1; then wslview "$url"
    elif command -v explorer.exe >/dev/null 2>&1; then explorer.exe "$url"
    elif command -v xdg-open    >/dev/null 2>&1; then xdg-open "$url"
    elif command -v open        >/dev/null 2>&1; then open "$url"
    else false; fi
  } >/dev/null 2>&1 || warn "couldn't open a browser, so visit it manually: $url"
}

# pause "msg" waits for the human to confirm they've done the manual part.
pause() {
  printf '  %s%s%s ' "$DIM" "${1:-Press Enter to continue}" "$RESET"
  read -r _ || true
}

# confirm "question" is a y/N gate; returns success on yes.
confirm() {
  local reply=""
  printf '  %s? %s [y/N] ' "$YELLOW" "$1"
  read -r reply || true
  [[ "$reply" =~ ^[Yy] ]]
}

# _existing KEY: current value of KEY in ENV_FILE, if any, with write_env's single
# quotes or a plain dotenv double-quoted value undone.
_existing() {
  [[ -f "$ENV_FILE" ]] || return 1
  local line value sq="'\\''"; line=$(grep -E "^${1}=" "$ENV_FILE" | tail -n1) || return 1
  value="${line#*=}"
  if [[ "$value" == \'*\' ]]; then value="${value:1:${#value}-2}"; value="${value//"$sq"/\'}"
  elif [[ "$value" == \"*\" ]]; then
    value="${value:1:${#value}-2}"
    [[ "$value" == *[\\\$\"]* ]] && return 1   # escapes, $ or ": can't decode safely; ask again
  fi
  printf '%s' "$value"
}

# ask KEY "Prompt" reads a value into $KEY. Offers the existing .env value as
# a default on re-runs (Enter keeps it). Visible input (non-secret), edited
# with Readline. Fails at EOF with no input.
ask() {
  local key="$1" prompt="$2" current input s=$'\001' e=$'\002' p rc=0
  current=$(_existing "$key" || true)
  # Readline needs the colour codes wrapped in \001..\002 to place the cursor.
  p="  $s$BOLD$e$prompt$s$RESET$e "
  [[ -n "$current" ]] && p+="$s$DIM${e}[Enter keeps current]$s$RESET$e "
  read -e -r -p "$p" input || rc=1
  if (( rc )) && [[ -z "$input" ]]; then return 1; fi
  [[ -z "$input" && -n "$current" ]] && input="$current"
  printf -v "$key" '%s' "$input"
}

# ask_secret KEY "Prompt" is like ask, but input is hidden.
ask_secret() {
  local key="$1" prompt="$2" current input rc=0
  current=$(_existing "$key" || true)
  if [[ -n "$current" ]]; then
    printf '  %s%s%s %s[Enter keeps current]%s ' "$BOLD" "$prompt" "$RESET" "$DIM" "$RESET"
  else
    printf '  %s%s%s ' "$BOLD" "$prompt" "$RESET"
  fi
  read -rs input || rc=1
  printf '\n'
  if (( rc )) && [[ -z "$input" ]]; then return 1; fi
  [[ -z "$input" && -n "$current" ]] && input="$current"
  printf -v "$key" '%s' "$input"
}

# write_env KEY VALUE upserts KEY='VALUE' into ENV_FILE (replaces any existing
# line) and sets $KEY. Idempotent. Creates ENV_FILE at mode 0600; writes through
# a symlink and keeps an existing file's mode.
write_env() {
  local key="$1" value="$2" tmp sq="'\\''"
  [[ -e "$ENV_FILE" ]] || (umask 077 && : > "$ENV_FILE")
  tmp=$(mktemp)
  grep -vE "^${key}=" "$ENV_FILE" > "$tmp" || true
  printf "%s='%s'\n" "$key" "${value//\'/$sq}" >> "$tmp"
  cat "$tmp" > "$ENV_FILE"
  rm -f "$tmp"
  printf -v "$key" '%s' "$value"
  WRITTEN_ENV+=("$key")
  printf '  %s✓ wrote%s %s → %s\n' "$GREEN" "$RESET" "$key" "$ENV_FILE"
}

# set_secret NAME VALUE sets a GitHub Actions repo secret via gh. Falls back
# to a warning (and records it) if gh is unavailable or unauthenticated.
set_secret() {
  local name="$1" value="$2"
  if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
    if printf '%s' "$value" | gh secret set "$name" >/dev/null 2>&1; then
      WRITTEN_SECRET+=("$name")
      printf '  %s✓ set%s GitHub secret %s\n' "$GREEN" "$RESET" "$name"
      return
    fi
  fi
  SKIPPED+=("GitHub secret $name (set it manually: gh secret set $name)")
  warn "skipped GitHub secret $name: gh not ready; set it later"
}

# set_var NAME VALUE sets a GitHub Actions repo variable (non-secret).
set_var() {
  local name="$1" value="$2"
  if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
    if gh variable set "$name" --body "$value" >/dev/null 2>&1; then
      printf '  %s✓ set%s GitHub variable %s\n' "$GREEN" "$RESET" "$name"
      return
    fi
  fi
  SKIPPED+=("GitHub variable $name")
  warn "skipped GitHub variable $name, gh not ready; set it later"
}

# finish clears, then shows a closing summary of everything configured.
finish() {
  _clear
  printf '\n%s%s  ✓ Setup complete%s\n' "$BOLD" "$GREEN" "$RESET"
  (( ${#WRITTEN_ENV[@]} ))    && note "wrote ${#WRITTEN_ENV[@]} value(s) to $ENV_FILE: ${WRITTEN_ENV[*]}"
  (( ${#WRITTEN_SECRET[@]} )) && note "set ${#WRITTEN_SECRET[@]} GitHub secret(s): ${WRITTEN_SECRET[*]}"
  if (( ${#SKIPPED[@]} )); then
    printf '\n'; warn "still to do by hand:"
    for s in "${SKIPPED[@]}"; do note "  - $s"; done
  fi
  printf '\n'
}

# ──────────────────────────────────────────────────────────────────────────
# STAGES: author this section. One stage() per step the human takes.
# Set TOTAL_STAGES to match the stages you write.
# Keep every stage inside run_wizard and the last line as is: bash then parses
# the whole file before the first prompt, so an edit mid-run can't break it.
# ──────────────────────────────────────────────────────────────────────────

ENV_FILE="${ENV_FILE:-/etc/aicc/.env}"

run_wizard() {

TOTAL_STAGES=8

banner "AICC 网站 P1 上线向导"

if [[ $EUID -ne 0 ]]; then
  warn "请用 sudo 运行：sudo bash scripts/aicc-wizard.sh"
  exit 1
fi
if ! command -v docker >/dev/null 2>&1; then
  warn "这台机器没有 docker；请在 AICC 的部署 VM 上运行。"
  exit 1
fi
if ! confirm "这台机器是 AICC 的部署 VM 吗？"; then
  warn "已停止。"
  exit 0
fi

# ── Stage 1: 监控账号 ─────────────────────────────────────────────────────
stage "前置：监控账号"
say "先注册/登录 healthchecks.io；没有也可以先跳过，稍后重跑本向导。"
say "UptimeRobot 等外部服务解析不到校园网 DNS；站点/证书改用本机脚本 + healthchecks 心跳。"
open_url "https://healthchecks.io/"
step "注册/登录 healthchecks.io，创建四个 check：AICC-deploy（部署收敛）、AICC-site（站点存活，5 分钟）、AICC-disk（磁盘，每日）、AICC-cert（证书到期，每日）。"
step "分别复制它们的 ping URL（https://hc-ping.com/...）。"

install -d -m 0755 /etc/aicc /opt/aicc

if confirm "现在有 healthchecks ping URL 吗？"; then
  for item in "HEALTHCHECK_URL:AICC-deploy" "SITE_HEALTHCHECK_URL:AICC-site" \
              "DISK_HEALTHCHECK_URL:AICC-disk" "CERT_HEALTHCHECK_URL:AICC-cert"; do
    key="${item%%:*}"; label="${item#*:}"
    ask_secret "$key" "粘贴 ${label} 的 ping URL：" || true
    value="${!key:-}"
    if [[ -n "$value" ]]; then
      write_env "$key" "$value"
    else
      warn "没有输入；跳过 ${label}。"
    fi
  done
else
  warn "跳过；稍后重跑本向导补上。"
fi

ask ALERT_EMAIL "告警收件邮箱/群地址（只打印，不写 .env）：" || true

# ── Stage 2: Day 0 只读核查 ───────────────────────────────────────────────
stage "Day 0：只读核查"
say "只读；不改配置、不 reload 网关。"

uname -a || true
docker --version || true
docker compose version || true
systemctl --version | head -n1 || true
nproc || true
free -h || true
df -hT / || true
df -hT /var/lib/docker || true

gateway_container="$(docker ps --filter publish=443 --format '{{.Names}}' | head -n1 || true)"
if [[ -n "$gateway_container" ]]; then
  say "检测到 443 网关容器：$gateway_container → 同机"
  TOPOLOGY="same-host"
  GATEWAY_CONTAINER="$gateway_container"
  docker inspect "$gateway_container" --format '{{json .NetworkSettings.Networks}}' || true
  detected_network="$(docker inspect "$gateway_container" --format '{{range $k,$v := .NetworkSettings.Networks}}{{$k}}{{"\n"}}{{end}}' | head -n1 || true)"
  ask GATEWAY_NETWORK "网关 Docker 网络名（回车用 ${detected_network}）：" || true
  [[ -z "${GATEWAY_NETWORK:-}" ]] && GATEWAY_NETWORK="$detected_network"
  if [[ -z "${GATEWAY_NETWORK:-}" ]]; then
    warn "网络名为空；先跳过，稍后重跑。"
  else
    write_env GATEWAY_NETWORK "$GATEWAY_NETWORK"
  fi
else
  say "没有 443 网关容器 → 异机"
  TOPOLOGY="remote"
  detected_ip="$(hostname -I 2>/dev/null | awk '{print $1}' || true)"
  ask VM_PRIVATE_IP "VM 私网 IP（回车用 ${detected_ip}）：" || true
  [[ -z "${VM_PRIVATE_IP:-}" ]] && VM_PRIVATE_IP="$detected_ip"
  if [[ -z "${VM_PRIVATE_IP:-}" ]]; then
    warn "私网 IP 为空；先跳过，稍后重跑。"
  else
    write_env VM_PRIVATE_IP "$VM_PRIVATE_IP"
  fi
fi

ask WEB_PORT "本机/私网端口（回车用 18081）：" || true
[[ -z "${WEB_PORT:-}" ]] && WEB_PORT="18081"
write_env WEB_PORT "$WEB_PORT"
write_env TOPOLOGY "$TOPOLOGY"

if confirm "现在做 3 次 GHCR 拉取测试？"; then
  release_image="$(curl -fsS --max-time 30 https://raw.githubusercontent.com/cuhksz-aicc/svc-platform/main/release/web-image || true)"
  if [[ "$release_image" =~ ^ghcr\.io/cuhksz-aicc/svc-platform-web@sha256:[0-9a-f]{64}$ ]]; then
    for i in 1 2 3; do
      /usr/bin/time -f "pull $i: %e s" docker pull "$release_image" || true
    done
    docker image inspect "$release_image" --format '{{index .RepoDigests 0}}' || true
  else
    warn "无法读取或校验发布清单；跳过 GHCR 拉取测试。"
  fi
fi

say "DNS / SNI 现状（可能还没配）："
getent hosts aicc.cuhk.edu.cn || true
openssl s_client -servername aicc.cuhk.edu.cn -connect aicc.cuhk.edu.cn:443 </dev/null 2>/dev/null | openssl x509 -noout -subject -dates || true
pause "看完按回车继续。"

# ── Stage 3: 主机目录 + repo + systemd ───────────────────────────────────
stage "主机目录 + ops-infra + systemd"
say "将要：创建 /opt/aicc /etc/aicc；clone/pull ops-infra；安装 systemd units。"
if confirm "继续？"; then
  install -d -m 0755 /opt/aicc /etc/aicc
  if [[ -d /opt/aicc/current/.git ]]; then
    git -C /opt/aicc/current pull --ff-only
  else
    git clone https://github.com/cuhksz-aicc/ops-infra.git /opt/aicc/current
  fi
  install -m 0644 /opt/aicc/current/systemd/aicc-deploy.service /etc/systemd/system/
  install -m 0644 /opt/aicc/current/systemd/aicc-deploy.timer /etc/systemd/system/
  install -m 0644 /opt/aicc/current/systemd/aicc-site.service /etc/systemd/system/
  install -m 0644 /opt/aicc/current/systemd/aicc-site.timer /etc/systemd/system/
  install -m 0644 /opt/aicc/current/systemd/aicc-disk.service /etc/systemd/system/
  install -m 0644 /opt/aicc/current/systemd/aicc-disk.timer /etc/systemd/system/
  install -m 0644 /opt/aicc/current/systemd/aicc-cert.service /etc/systemd/system/
  install -m 0644 /opt/aicc/current/systemd/aicc-cert.timer /etc/systemd/system/
  systemctl daemon-reload
  say "已安装；先不启用 timer。"
else
  warn "跳过。"
fi

# ── Stage 4: 本机验收 ─────────────────────────────────────────────────────
stage "本机验收（TOPOLOGY=local）"
say "先不接网关，确认容器、healthcheck、404。"
if confirm "开始本机部署？"; then
  ( cd /opt/aicc/current && bash deploy.sh --topology local )
  curl -fsS -H "Host: aicc.cuhk.edu.cn" "http://127.0.0.1:${WEB_PORT}/healthz" && echo
  curl -fsSI -H "Host: aicc.cuhk.edu.cn" "http://127.0.0.1:${WEB_PORT}/" | head -n 10
  curl -fsSI -H "Host: aicc.cuhk.edu.cn" "http://127.0.0.1:${WEB_PORT}/nope" | head -n 3 || true
else
  warn "跳过。"
fi

# ── Stage 5: DNS + 网关 server 块 ────────────────────────────────────────
stage "DNS + 网关 server 块"
say "在 DNS 加 aicc.cuhk.edu.cn；在网关加 HTTPS server 块。"
say "模板：ops-infra/runbook.md 或 org-internal/docs/ops/gateway-server-block.md。"
open_url "https://github.com/cuhksz-aicc/org-internal/blob/main/docs/ops/gateway-server-block.md"

if [[ "$TOPOLOGY" == "same-host" && -n "${GATEWAY_CONTAINER:-}" ]]; then
  if confirm "server 块已加、nginx -t 通过？"; then
    docker exec "$GATEWAY_CONTAINER" nginx -t
    if confirm "reload 网关？"; then
      docker exec "$GATEWAY_CONTAINER" nginx -s reload
    fi
  fi
else
  say "异机：在网关侧加 server 块，反代到 ${VM_PRIVATE_IP}:${WEB_PORT}；改完 nginx -t + reload。"
  pause "完成后按回车。"
fi

getent hosts aicc.cuhk.edu.cn || warn "DNS 还没解析；等生效后重跑。"
pause "DNS 和网关都好了，按回车继续。"

# ── Stage 6: 公开切换 ────────────────────────────────────────────────────
stage "公开切换 + 验收"
if confirm "启用 aicc-deploy.timer 并跑一次？"; then
  systemctl enable --now aicc-deploy.timer aicc-site.timer aicc-disk.timer aicc-cert.timer
  systemctl start aicc-deploy.service
fi

say "公开验收："
curl -sSI https://aicc.cuhk.edu.cn/ | head -n 10 || true
curl -fsS https://aicc.cuhk.edu.cn/healthz && echo
openssl s_client -servername aicc.cuhk.edu.cn -connect aicc.cuhk.edu.cn:443 </dev/null 2>/dev/null | openssl x509 -noout -subject -dates || true

if confirm "公开验收通过（X-AICC-Site + /healthz + SNI）？"; then
  say "公开入口完成。"
else
  warn "回滚：systemctl stop aicc-deploy.timer；cd /opt/aicc/current && bash deploy.sh --topology local；恢复网关备份。"
fi

# ── Stage 7: 监控告警测试 ────────────────────────────────────────────────
stage "监控告警测试"
say "站点仅校园网可达；UptimeRobot 等外部服务解析不到内网 DNS。"
say "healthchecks 心跳 + 本机脚本覆盖站点、证书、磁盘和部署收敛。"
for item in "HEALTHCHECK_URL:AICC-deploy" "SITE_HEALTHCHECK_URL:AICC-site" \
            "DISK_HEALTHCHECK_URL:AICC-disk" "CERT_HEALTHCHECK_URL:AICC-cert"; do
  key="${item%%:*}"; label="${item#*:}"
  value="${!key:-}"
  if [[ -n "$value" ]]; then
    step "healthchecks：手动 ping ${value%/}/fail，确认 ${label} 失败告警。"
  fi
done
if ! confirm "测试告警收到了？"; then
  warn "还没收到；检查收件箱/垃圾箱，或换收件人。"
fi

# ── Stage 8: 交接 ────────────────────────────────────────────────────────
stage "交接"
say "把以下值填进 docs/ops/runbook.md 与 handover.md："
printf '  TOPOLOGY=%s\n  GATEWAY_CONTAINER=%s\n  GATEWAY_NETWORK=%s\n  VM_PRIVATE_IP=%s\n  WEB_PORT=%s\n  ALERT_EMAIL=%s\n' \
  "${TOPOLOGY:-}" "${GATEWAY_CONTAINER:-}" "${GATEWAY_NETWORK:-}" "${VM_PRIVATE_IP:-}" "${WEB_PORT:-}" "${ALERT_EMAIL:-}"
ask SECOND_PERSON "第二个人（姓名/GitHub handle，可留空）：" || true
ask CONTENT_OWNER "内容 owner（可留空）：" || true
say "然后按 docs/ops/handover.md 的头 7 天清单走一遍。"

finish
}

run_wizard "$@"; exit
