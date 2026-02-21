#!/usr/bin/env bash
set -euo pipefail

SCRIPT_NAME="openclaw-installer"
NVM_INSTALL_URL="https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.3/install.sh"
MIN_NODE_MAJOR=20
MIN_NPM_MAJOR=10
FORCE_CN=0
DRY_RUN=0
SKIP_UPGRADE=0
USE_SYSTEM_NODE=0
OS_TYPE=""
OS_PRETTY=""
ARCH=""
PKG_MANAGER=""
NVM_READY=0
TEST_SCENARIO="${OPENCLAW_TEST_SCENARIO:-}"

is_cn_locale() {
  local locale="${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}"
  [[ "$locale" =~ ^zh_ ]]
}

if is_cn_locale; then
  LANG_CN=1
else
  LANG_CN=0
fi

tr_msg() {
  local zh="$1"
  local en="$2"
  if [[ "$LANG_CN" -eq 1 ]]; then
    printf '%s\n' "$zh"
  else
    printf '%s\n' "$en"
  fi
}

step() { printf '[CHECK] %s\n' "$1"; }
success() { printf '[OK] %s\n' "$1"; }
warn() { printf '[WARN] %s\n' "$1"; }
error_msg() { printf '[ERROR] %s\n' "$1" >&2; }
info() { printf '   %s\n' "$1"; }

scenario_has() {
  local key="$1"
  [[ ",${TEST_SCENARIO}," == *",${key},"* ]]
}

usage() {
  cat <<USAGE
Usage: $0 [--cn] [--dry-run] [--help]
  --cn       Force CN npm mirror (https://registry.npmmirror.com)
  --dry-run  Detect and print actions only, without making changes
  --help     Show this help
USAGE
}

fail_with_help() {
  local title="$1"
  local causes="$2"
  local fixes="$3"
  local fallback="$4"
  error_msg "$title"
  info "$(tr_msg "[INFO] 可能原因:" "[INFO] Possible reasons:")"
  printf '%b\n' "$causes"
  info "$(tr_msg "[FIX] 解决方案:" "[FIX] Fix:")"
  printf '%b\n' "$fixes"
  info "$(tr_msg "[HELP] 仍然失败?" "[HELP] Still blocked?")"
  info "$fallback"
  exit 1
}

run_cmd() {
  local cmd="$1"
  info "$(tr_msg "执行: $cmd" "Running: $cmd")"
  if [[ "$DRY_RUN" -eq 1 ]]; then
    return 0
  fi
  bash -c "$cmd"
}

command_exists() {
  local cmd="$1"
  if scenario_has "missing-${cmd}"; then
    return 1
  fi
  command -v "$cmd" >/dev/null 2>&1
}

capture_version() {
  local cmd="$1"
  local regex="$2"
  local output version
  if ! command_exists "$cmd"; then
    printf 'N/A\n'
    return
  fi

  if scenario_has "low-node" && [[ "$cmd" == "node" ]]; then
    printf 'v16.20.2\n'
    return
  fi
  if scenario_has "low-node" && [[ "$cmd" == "npm" ]]; then
    printf '8.19.4\n'
    return
  fi

  output="$($cmd --version 2>/dev/null || true)"
  version="$(printf '%s' "$output" | grep -Eo "$regex" | head -n1 || true)"
  printf '%s\n' "${version:-unknown}"
}

major_from_version() {
  local v="$1"
  v="${v#v}"
  printf '%s\n' "$v" | awk -F. '{print $1}'
}

detect_arch() {
  local raw
  raw="$(uname -m)"
  case "$raw" in
    x86_64|amd64) ARCH="x64" ;;
    arm64|aarch64) ARCH="arm64" ;;
    *) ARCH="$raw" ;;
  esac
}

detect_os() {
  local uname_s
  uname_s="$(uname -s)"
  if [[ "$uname_s" == "Darwin" ]]; then
    OS_TYPE="macOS"
    OS_PRETTY="$(sw_vers -productName 2>/dev/null) $(sw_vers -productVersion 2>/dev/null)"
    PKG_MANAGER="macos"
    return
  fi

  if [[ -f /etc/os-release ]]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    OS_PRETTY="${PRETTY_NAME:-Linux}"
    case "${ID:-}" in
      ubuntu)
        OS_TYPE="Ubuntu"
        PKG_MANAGER="apt"
        ;;
      debian)
        OS_TYPE="Debian"
        PKG_MANAGER="apt"
        ;;
      fedora)
        OS_TYPE="Fedora"
        PKG_MANAGER="dnf"
        ;;
      centos|rhel|rocky|almalinux)
        OS_TYPE="CentOS/RHEL"
        if command_exists dnf; then
          PKG_MANAGER="dnf"
        else
          PKG_MANAGER="yum"
        fi
        ;;
      arch|manjaro)
        OS_TYPE="Arch"
        PKG_MANAGER="pacman"
        ;;
      *)
        OS_TYPE="Linux"
        PKG_MANAGER="unknown"
        ;;
    esac
  else
    OS_TYPE="Linux"
    OS_PRETTY="Linux"
    PKG_MANAGER="unknown"
  fi
}

source_nvm() {
  if [[ -n "${NVM_DIR:-}" && -s "${NVM_DIR}/nvm.sh" ]]; then
    # shellcheck disable=SC1090
    . "${NVM_DIR}/nvm.sh"
  fi
  if command_exists nvm; then
    NVM_READY=1
    return
  fi

  local candidates=("$HOME/.nvm/nvm.sh" "${XDG_CONFIG_HOME:-$HOME/.config}/nvm/nvm.sh")
  local candidate
  for candidate in "${candidates[@]}"; do
    if [[ -s "$candidate" ]]; then
      # shellcheck disable=SC1090
      . "$candidate"
      if command_exists nvm; then
        NVM_READY=1
        return
      fi
    fi
  done
}

print_env_status() {
  local git_v node_v npm_v nvm_v claw_v
  git_v="$(capture_version git '[0-9]+\.[0-9]+\.[0-9]+')"
  node_v="$(capture_version node 'v?[0-9]+\.[0-9]+\.[0-9]+')"
  npm_v="$(capture_version npm '[0-9]+\.[0-9]+\.[0-9]+')"

  source_nvm
  if command_exists nvm; then
    nvm_v="$(nvm --version 2>/dev/null || echo unknown)"
  else
    nvm_v="N/A"
  fi

  if command_exists openclaw; then
    claw_v="$(openclaw --version 2>/dev/null | head -n1 || echo unknown)"
  else
    claw_v="N/A"
  fi

  step "$(tr_msg "检测系统环境..." "Checking system environment...")"
  info "$(tr_msg "系统: ${OS_PRETTY} (${ARCH})" "System: ${OS_PRETTY} (${ARCH})")"

  if command_exists git; then
    info "Git: [OK] $(tr_msg "已安装" "Installed") (${git_v})"
  else
    info "Git: [ERROR] $(tr_msg "未安装" "Not installed")"
  fi

  if command_exists node; then
    info "Node.js: [OK] $(tr_msg "已安装" "Installed") (${node_v})"
  else
    info "Node.js: [ERROR] $(tr_msg "未安装" "Not installed")"
  fi

  if command_exists npm; then
    info "npm: [OK] $(tr_msg "已安装" "Installed") (${npm_v})"
  else
    info "npm: [ERROR] $(tr_msg "未安装" "Not installed")"
  fi

  if command_exists nvm; then
    info "nvm: [OK] $(tr_msg "已安装" "Installed") (${nvm_v})"
  else
    info "nvm: [ERROR] $(tr_msg "未安装" "Not installed")"
  fi

  if command_exists openclaw; then
    info "OpenClaw: [OK] $(tr_msg "已安装" "Installed") (${claw_v})"
  else
    info "OpenClaw: [ERROR] $(tr_msg "未安装" "Not installed")"
  fi
}

prompt_upgrade_if_needed() {
  if ! command_exists openclaw; then
    return
  fi

  local answer
  if [[ -t 0 ]]; then
    printf '%s' "$(tr_msg "OpenClaw 已安装，是否升级到最新版? [Y/n]: " "OpenClaw is already installed. Upgrade to latest? [Y/n]: ")"
    read -r answer
    case "${answer:-Y}" in
      n|N|no|NO)
        SKIP_UPGRADE=1
        ;;
      *)
        SKIP_UPGRADE=0
        ;;
    esac
  else
    SKIP_UPGRADE=0
  fi
}

run_sudo_install() {
  local cmd="$1"

  if scenario_has "sudo-fail"; then
    return 1
  fi

  if [[ "$DRY_RUN" -eq 1 ]]; then
    info "$(tr_msg "执行: $cmd" "Running: $cmd")"
    return 0
  fi

  if command_exists sudo; then
    if bash -c "$cmd"; then
      return 0
    fi
  else
    return 1
  fi
  return 1
}

install_git() {
  if command_exists git; then
    success "$(tr_msg "Git 已安装，跳过。" "Git already installed, skipping.")"
    return
  fi

  step "$(tr_msg "安装 Git..." "Installing Git...")"
  case "$PKG_MANAGER" in
    macos)
      run_cmd "xcode-select --install" || fail_with_help \
        "$(tr_msg "无法触发 Xcode Command Line Tools 安装。" "Failed to trigger Xcode Command Line Tools installation.")" \
        " - $(tr_msg "系统弹窗被阻止" "System dialog was blocked")\n - $(tr_msg "机器策略禁止安装开发工具" "Device policy blocks developer tools")" \
        " - $(tr_msg "手动运行: xcode-select --install" "Run manually: xcode-select --install")\n - $(tr_msg "如果没有弹窗，请打开 系统设置 > 软件更新" "If no popup appears, open System Settings > Software Update")" \
        "https://discord.com/invite/clawd"
      ;;
    apt)
      if ! run_sudo_install "sudo apt-get update && sudo apt-get install -y git"; then
        fail_with_help \
          "$(tr_msg "安装 Git 需要管理员权限，但 sudo 失败了。" "Installing Git requires admin privileges, but sudo failed.")" \
          " - $(tr_msg "当前用户没有 sudo 权限" "Current user has no sudo privileges")\n - $(tr_msg "sudo 密码输入错误或被策略阻止" "Wrong sudo password or policy restrictions")" \
          " - $(tr_msg "请手动运行: sudo apt-get install git" "Run manually: sudo apt-get install git")\n - $(tr_msg "如为公司设备，请联系管理员授权" "If this is a managed machine, contact your admin")" \
          "https://discord.com/invite/clawd"
      fi
      ;;
    dnf)
      if ! run_sudo_install "sudo dnf install -y git"; then
        fail_with_help \
          "$(tr_msg "安装 Git 需要管理员权限，但 sudo 失败了。" "Installing Git requires admin privileges, but sudo failed.")" \
          " - $(tr_msg "当前用户没有 sudo 权限" "Current user has no sudo privileges")\n - $(tr_msg "sudo 密码输入错误或被策略阻止" "Wrong sudo password or policy restrictions")" \
          " - $(tr_msg "请手动运行: sudo dnf install git" "Run manually: sudo dnf install git")\n - $(tr_msg "如为公司设备，请联系管理员授权" "If this is a managed machine, contact your admin")" \
          "https://discord.com/invite/clawd"
      fi
      ;;
    yum)
      if ! run_sudo_install "sudo yum install -y git"; then
        fail_with_help \
          "$(tr_msg "安装 Git 需要管理员权限，但 sudo 失败了。" "Installing Git requires admin privileges, but sudo failed.")" \
          " - $(tr_msg "当前用户没有 sudo 权限" "Current user has no sudo privileges")\n - $(tr_msg "sudo 密码输入错误或被策略阻止" "Wrong sudo password or policy restrictions")" \
          " - $(tr_msg "请手动运行: sudo yum install git" "Run manually: sudo yum install git")\n - $(tr_msg "如为公司设备，请联系管理员授权" "If this is a managed machine, contact your admin")" \
          "https://discord.com/invite/clawd"
      fi
      ;;
    pacman)
      if ! run_sudo_install "sudo pacman -S --noconfirm git"; then
        fail_with_help \
          "$(tr_msg "安装 Git 需要管理员权限，但 sudo 失败了。" "Installing Git requires admin privileges, but sudo failed.")" \
          " - $(tr_msg "当前用户没有 sudo 权限" "Current user has no sudo privileges")\n - $(tr_msg "sudo 密码输入错误或被策略阻止" "Wrong sudo password or policy restrictions")" \
          " - $(tr_msg "请手动运行: sudo pacman -S git" "Run manually: sudo pacman -S git")\n - $(tr_msg "如为公司设备，请联系管理员授权" "If this is a managed machine, contact your admin")" \
          "https://discord.com/invite/clawd"
      fi
      ;;
    *)
      fail_with_help \
        "$(tr_msg "无法自动安装 Git：暂不支持该 Linux 发行版。" "Cannot auto-install Git: unsupported Linux distribution.")" \
        " - $(tr_msg "系统包管理器不在预设列表中" "Package manager is not in the supported list")" \
        " - $(tr_msg "请手动安装 Git 后重试" "Install Git manually, then rerun this script")" \
        "https://discord.com/invite/clawd"
      ;;
  esac

  if command_exists git; then
    success "$(tr_msg "Git 安装完成。" "Git installation completed.")"
  elif [[ "$DRY_RUN" -eq 1 ]]; then
    success "$(tr_msg "Dry-run: Git 安装步骤检查通过。" "Dry-run: Git installation step validated.")"
  else
    fail_with_help \
      "$(tr_msg "Git 安装后仍未找到 git 命令。" "git command still missing after installation.")" \
      " - $(tr_msg "安装过程被系统策略回滚" "Installation was rolled back by system policy")\n - $(tr_msg "终端 PATH 未刷新" "Terminal PATH not refreshed")" \
      " - $(tr_msg "重新打开终端并运行: git --version" "Restart terminal and run: git --version")" \
      "https://discord.com/invite/clawd"
  fi
}

system_node_is_sufficient() {
  if ! command_exists node || ! command_exists npm; then
    return 1
  fi

  local node_v npm_v node_major npm_major
  node_v="$(capture_version node 'v?[0-9]+\.[0-9]+\.[0-9]+')"
  npm_v="$(capture_version npm '[0-9]+\.[0-9]+\.[0-9]+')"
  node_major="$(major_from_version "$node_v")"
  npm_major="$(major_from_version "$npm_v")"

  [[ "$node_major" -ge "$MIN_NODE_MAJOR" && "$npm_major" -ge "$MIN_NPM_MAJOR" ]]
}

install_nvm_if_needed() {
  source_nvm
  if command_exists nvm; then
    success "$(tr_msg "nvm 已安装，跳过。" "nvm already installed, skipping.")"
    return
  fi

  if system_node_is_sufficient; then
    USE_SYSTEM_NODE=1
    success "$(tr_msg "系统 Node.js/npm 版本满足要求，跳过 nvm。" "System Node.js/npm meet requirements, skipping nvm.")"
    return
  fi

  step "$(tr_msg "安装 nvm..." "Installing nvm...")"
  info "$(tr_msg "执行: curl -o- ${NVM_INSTALL_URL} | bash" "Running: curl -o- ${NVM_INSTALL_URL} | bash")"

  if [[ "$DRY_RUN" -eq 0 ]]; then
    if scenario_has "curl-fail"; then
      false
    fi

    if ! curl -o- "$NVM_INSTALL_URL" | bash; then
      fail_with_help \
        "$(tr_msg "下载 nvm 失败，可能是网络问题。" "Failed to download nvm, likely a network issue.")" \
        " - $(tr_msg "网络不稳定或 DNS 解析失败" "Unstable network or DNS resolution failure")\n - $(tr_msg "公司网络阻止访问 GitHub" "Corporate firewall blocks GitHub")" \
        " 1. $(tr_msg "检查网络连接" "Check your network connection")\n 2. $(tr_msg "中国大陆可尝试代理: export https_proxy=http://代理地址:端口" "In mainland China, set proxy: export https_proxy=http://proxy:port")\n 3. $(tr_msg "手动安装 nvm: https://github.com/nvm-sh/nvm#installing-and-updating" "Manual install: https://github.com/nvm-sh/nvm#installing-and-updating")" \
        "https://discord.com/invite/clawd"
    fi

    if [[ -f "$HOME/.bashrc" ]]; then
      # shellcheck disable=SC1090
      . "$HOME/.bashrc" || true
    fi
    if [[ -f "$HOME/.zshrc" ]]; then
      # shellcheck disable=SC1090
      . "$HOME/.zshrc" || true
    fi
  fi

  source_nvm
  if command_exists nvm || [[ "$DRY_RUN" -eq 1 ]]; then
    success "$(tr_msg "nvm 安装完成。" "nvm installation completed.")"
  else
    fail_with_help \
      "$(tr_msg "nvm 安装完成后仍无法使用。" "nvm still unavailable after installation.")" \
      " - $(tr_msg "shell 配置文件未加载" "Shell profile not loaded")\n - $(tr_msg "安装脚本未写入 NVM_DIR" "Installer did not write NVM_DIR")" \
      " - $(tr_msg "运行: source ~/.bashrc 或 source ~/.zshrc" "Run: source ~/.bashrc or source ~/.zshrc")" \
      "https://discord.com/invite/clawd"
  fi
}

ensure_node() {
  if [[ "$USE_SYSTEM_NODE" -eq 1 ]]; then
    success "$(tr_msg "使用系统 Node.js 环境。" "Using system Node.js environment.")"
    return
  fi

  source_nvm

  local node_v npm_v node_major npm_major
  node_v="$(capture_version node 'v?[0-9]+\.[0-9]+\.[0-9]+')"
  npm_v="$(capture_version npm '[0-9]+\.[0-9]+\.[0-9]+')"
  node_major="$(major_from_version "$node_v")"
  npm_major="$(major_from_version "$npm_v")"

  if command_exists node && [[ "$node_major" -lt "$MIN_NODE_MAJOR" ]]; then
    warn "$(tr_msg "Node.js 版本太低 (${node_v})，OpenClaw 需要 v20+。正在安装最新 LTS..." "Node.js version is too low (${node_v}); OpenClaw requires v20+. Installing latest LTS...")"
  fi

  if [[ "$DRY_RUN" -eq 1 ]]; then
    info "$(tr_msg "执行: nvm install --lts" "Running: nvm install --lts")"
    info "$(tr_msg "执行: nvm use --lts" "Running: nvm use --lts")"
    info "$(tr_msg "执行: nvm alias default lts/*" "Running: nvm alias default lts/*")"
    success "$(tr_msg "Dry-run: Node.js 安装步骤检查通过。" "Dry-run: Node.js installation step validated.")"
    return
  fi

  if ! command_exists nvm; then
    fail_with_help \
      "$(tr_msg "未找到 nvm，无法安装 Node.js LTS。" "nvm not found; cannot install Node.js LTS.")" \
      " - $(tr_msg "nvm 安装失败或未加载" "nvm installation failed or not loaded")" \
      " - $(tr_msg "重新运行安装脚本，或手动 source nvm.sh" "Rerun installer, or manually source nvm.sh")" \
      "https://discord.com/invite/clawd"
  fi

  info "$(tr_msg "执行: nvm install --lts" "Running: nvm install --lts")"
  nvm install --lts
  info "$(tr_msg "执行: nvm use --lts" "Running: nvm use --lts")"
  nvm use --lts
  info "$(tr_msg "执行: nvm alias default lts/*" "Running: nvm alias default lts/*")"
  nvm alias default 'lts/*' >/dev/null

  node_v="$(capture_version node 'v?[0-9]+\.[0-9]+\.[0-9]+')"
  npm_v="$(capture_version npm '[0-9]+\.[0-9]+\.[0-9]+')"
  node_major="$(major_from_version "$node_v")"
  npm_major="$(major_from_version "$npm_v")"

  if [[ "$node_major" -lt "$MIN_NODE_MAJOR" || "$npm_major" -lt "$MIN_NPM_MAJOR" ]]; then
    fail_with_help \
      "$(tr_msg "Node.js/npm 版本仍不满足要求。" "Node.js/npm versions still do not meet requirements.")" \
      " - $(tr_msg "nvm 安装到了旧 LTS 版本" "nvm installed an older LTS release")\n - $(tr_msg "shell 中 node 指向系统旧版本" "Shell still points to old system Node")" \
      " - $(tr_msg "运行: nvm list && nvm use --lts" "Run: nvm list && nvm use --lts")\n - $(tr_msg "确认 node --version >= v20，npm --version >= 10" "Confirm node --version >= v20 and npm --version >= 10")" \
      "https://discord.com/invite/clawd"
  fi

  success "$(tr_msg "Node.js 环境已就绪 (${node_v}, npm ${npm_v})。" "Node.js environment ready (${node_v}, npm ${npm_v}).")"
}

set_npm_registry_if_needed() {
  local use_mirror=0

  if [[ "$FORCE_CN" -eq 1 ]]; then
    use_mirror=1
  elif scenario_has "no-network"; then
    use_mirror=1
  elif ! curl -s --max-time 3 https://registry.npmjs.org >/dev/null; then
    use_mirror=1
  fi

  if [[ "$use_mirror" -eq 1 ]]; then
    warn "$(tr_msg "npm 官方源不可用，自动切换到中国镜像源。" "npm official registry unreachable, switching to CN mirror.")"
    run_cmd "npm config set registry https://registry.npmmirror.com"
  fi
}

analyze_npm_error() {
  local content="$1"
  if grep -q "EACCES" <<<"$content"; then
    printf '%s\n' "EACCES"
  elif grep -Eq "ETIMEOUT|ECONNREFUSED|ENOTFOUND" <<<"$content"; then
    printf '%s\n' "NETWORK"
  elif grep -q "ERESOLVE" <<<"$content"; then
    printf '%s\n' "ERESOLVE"
  else
    printf '%s\n' "OTHER"
  fi
}

install_openclaw() {
  if [[ "$SKIP_UPGRADE" -eq 1 ]]; then
    warn "$(tr_msg "你选择了跳过升级，保持当前 OpenClaw 版本。" "Upgrade skipped; keeping current OpenClaw version.")"
    return
  fi

  step "$(tr_msg "安装 OpenClaw..." "Installing OpenClaw...")"
  set_npm_registry_if_needed

  local tmp_log err_type
  tmp_log="$(mktemp)"

  info "$(tr_msg "执行: npm install -g openclaw" "Running: npm install -g openclaw")"
  if [[ "$DRY_RUN" -eq 1 ]]; then
    rm -f "$tmp_log"
    success "$(tr_msg "Dry-run: OpenClaw 安装步骤检查通过。" "Dry-run: OpenClaw installation step validated.")"
    return
  fi

  if scenario_has "npm-eacces"; then
    printf 'npm ERR! code EACCES\n' >"$tmp_log"
    false || true
  elif scenario_has "npm-timeout"; then
    printf 'npm ERR! code ETIMEOUT\n' >"$tmp_log"
    false || true
  elif scenario_has "npm-eresolve"; then
    printf 'npm ERR! code ERESOLVE\n' >"$tmp_log"
    false || true
  fi

  if ! npm install -g openclaw >"$tmp_log" 2>&1; then
    err_type="$(analyze_npm_error "$(cat "$tmp_log")")"
    case "$err_type" in
      EACCES)
        fail_with_help \
          "$(tr_msg "安装 OpenClaw 失败：权限不足。" "OpenClaw installation failed: insufficient permissions.")" \
          " - $(tr_msg "当前 npm 全局目录需要管理员权限" "Global npm directory requires admin rights")\n - $(tr_msg "当前 shell 没有使用 nvm 环境" "Current shell is not using nvm-managed Node")" \
          " - $(tr_msg "如果你没用 nvm，请运行: sudo npm install -g openclaw" "If not using nvm, run: sudo npm install -g openclaw")\n - $(tr_msg "推荐先使用 nvm 管理 Node，避免全局 sudo" "Use nvm-managed Node to avoid global sudo")" \
          "https://discord.com/invite/clawd"
        ;;
      NETWORK)
        fail_with_help \
          "$(tr_msg "安装 OpenClaw 失败：网络超时或连接被拒绝。" "OpenClaw installation failed: network timeout or refused connection.")" \
          " - $(tr_msg "网络波动或 DNS 故障" "Network instability or DNS issues")\n - $(tr_msg "公司网络限制 npm 下载" "Corporate network restrictions block npm")" \
          " - $(tr_msg "设置镜像: npm config set registry https://registry.npmmirror.com" "Set mirror: npm config set registry https://registry.npmmirror.com")\n - $(tr_msg "或设置代理: npm config set proxy http://代理地址:端口" "Or configure proxy: npm config set proxy http://proxy:port")" \
          "https://discord.com/invite/clawd"
        ;;
      ERESOLVE)
        fail_with_help \
          "$(tr_msg "安装 OpenClaw 失败：依赖解析冲突。" "OpenClaw installation failed: dependency resolution conflict.")" \
          " - $(tr_msg "npm 依赖树冲突" "npm dependency tree conflict")" \
          " - $(tr_msg "运行: npm install -g openclaw --force" "Run: npm install -g openclaw --force")" \
          "https://discord.com/invite/clawd"
        ;;
      *)
        fail_with_help \
          "$(tr_msg "安装 OpenClaw 失败：发生未知错误。" "OpenClaw installation failed: unknown error.")" \
          " - $(tr_msg "npm 执行中出现非预期问题" "Unexpected issue during npm execution")" \
          " - $(tr_msg "查看报错并重试: npm install -g openclaw" "Review logs and retry: npm install -g openclaw")" \
          "$(tr_msg "请截图报错并到 Discord 求助: https://discord.com/invite/clawd" "Share a screenshot in Discord: https://discord.com/invite/clawd")"
        ;;
    esac
  fi

  rm -f "$tmp_log"
  success "$(tr_msg "OpenClaw 安装完成。" "OpenClaw installation completed.")"
}

verify_installation() {
  step "$(tr_msg "验证安装结果..." "Verifying installation...")"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    success "$(tr_msg "Dry-run: 验证步骤通过。" "Dry-run: verification step passed.")"
    return
  fi

  if ! command_exists openclaw; then
    fail_with_help \
      "$(tr_msg "安装后未找到 openclaw 命令。" "openclaw command not found after installation.")" \
      " - $(tr_msg "PATH 未刷新" "PATH not refreshed")\n - $(tr_msg "npm 全局 bin 不在 PATH" "npm global bin is not in PATH")" \
      " - $(tr_msg "运行: npm bin -g" "Run: npm bin -g")\n - $(tr_msg "将该路径加入 ~/.bashrc 或 ~/.zshrc 的 PATH" "Add that path to your shell PATH")" \
      "https://discord.com/invite/clawd"
  fi

  local version location
  version="$(openclaw --version 2>/dev/null | head -n1 || echo unknown)"
  location="$(command -v openclaw)"

  success "$(tr_msg "OpenClaw 安装成功！" "OpenClaw installed successfully!")"
  info "$(tr_msg "版本: ${version}" "Version: ${version}")"
  info "$(tr_msg "位置: ${location}" "Path: ${location}")"
  printf '\n'
  printf '[NEXT] %s\n' "$(tr_msg "下一步: 运行以下命令开始配置" "Next step: run this command to start onboarding")"
  info "openclaw onboard"
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --cn)
        FORCE_CN=1
        ;;
      --dry-run)
        DRY_RUN=1
        ;;
      --help|-h)
        usage
        exit 0
        ;;
      *)
        error_msg "$(tr_msg "未知参数: $1" "Unknown argument: $1")"
        usage
        exit 1
        ;;
    esac
    shift
  done
}

main() {
  parse_args "$@"
  detect_os
  detect_arch
  print_env_status
  prompt_upgrade_if_needed
  install_git
  install_nvm_if_needed
  ensure_node
  install_openclaw
  verify_installation
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
