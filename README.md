# openclaw-installer

One-click installer for OpenClaw on Linux/macOS and Windows.
面向新手用户的 OpenClaw 一键安装脚本（Linux/macOS + Windows）。

## Quick Install / 一键安装

### Linux / macOS
```bash
curl -fsSL https://raw.githubusercontent.com/allvegetable/openclaw-installer/main/install.sh | bash
```

Force CN mirror:
```bash
curl -fsSL https://raw.githubusercontent.com/allvegetable/openclaw-installer/main/install.sh | bash -s -- --cn
```

Dry run (check only):
```bash
curl -fsSL https://raw.githubusercontent.com/allvegetable/openclaw-installer/main/install.sh | bash -s -- --dry-run
```

### Windows (PowerShell, Run as Administrator)
```powershell
irm https://raw.githubusercontent.com/allvegetable/openclaw-installer/main/install.ps1 | iex
```

## Manual Install (No `curl|bash`) / 手动安装（不使用 `curl|bash`）

### Linux / macOS
```bash
git clone https://github.com/allvegetable/openclaw-installer.git
cd openclaw-installer
chmod +x install.sh
./install.sh
```

### Windows
```powershell
git clone https://github.com/allvegetable/openclaw-installer.git
cd openclaw-installer
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

## What It Does / 脚本做了什么

- Detect OS, architecture, and existing tools (`git`, `node`, `npm`, `nvm`, `openclaw`)
- Install missing dependencies
- Ensure Node.js LTS meets OpenClaw requirements (`node>=20`, `npm>=10`)
- Install `openclaw` globally and verify
- Print clear troubleshooting steps on failure

## FAQ / 常见问题

### 1) Network errors (`ETIMEOUT`, download failed) / 网络超时
- Check internet and DNS.
- Use CN mirror:
  ```bash
  npm config set registry https://registry.npmmirror.com
  ```
- If behind proxy:
  ```bash
  export https_proxy=http://<proxy-host>:<port>
  npm config set proxy http://<proxy-host>:<port>
  ```

### 2) Permission error (`EACCES`) / 权限问题
- Linux/macOS without nvm may require:
  ```bash
  sudo npm install -g openclaw
  ```
- Recommended: install and use nvm to avoid global sudo.

### 3) Node version too low / Node 版本过低
- OpenClaw requires Node.js 20+ and npm 10+.
- Run installer again; it will install/use LTS via nvm when needed.

### 4) Windows blocked by Defender/firewall / Windows 防火墙或杀毒拦截
- Temporarily allow installer execution.
- Re-run PowerShell as Administrator.

## Uninstall / 卸载

### Remove OpenClaw only / 仅卸载 OpenClaw
```bash
npm uninstall -g openclaw
```

```powershell
npm uninstall -g openclaw
```

### Remove nvm-managed Node versions (Linux/macOS) / 删除 nvm Node 版本
```bash
nvm ls
nvm uninstall <version>
```

### Remove nvm-windows (Windows) / 卸载 nvm-windows
- Use “Apps & Features” in Windows Settings to uninstall **NVM for Windows**.

## Notes / 说明

- Scripts use HTTPS only.
- No user data is collected.
- Safe to re-run (idempotent).
- Node installed by nvm does not replace your system Node permanently.
