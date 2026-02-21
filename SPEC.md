# openclaw-installer — 一键安装脚本

## 概述
面向电脑小白的 OpenClaw 一键安装程序。自动检测环境、安装依赖、安装 OpenClaw 最新版，所有报错给出人话提示和解决方案。

## 产出文件

```
openclaw-installer/
├── install.sh          # Linux/macOS 安装脚本（Bash）
├── install.ps1         # Windows 安装脚本（PowerShell）
├── README.md           # 使用说明（中英双语）
└── test/
    ├── test_linux.sh   # Linux 脚本自测（dry-run 模式）
    └── test_windows.ps1
```

## 使用方式

Linux/macOS 用户一行命令：
```bash
curl -fsSL https://raw.githubusercontent.com/allvegetable/openclaw-installer/main/install.sh | bash
```

Windows 用户在 PowerShell（管理员）里：
```powershell
irm https://raw.githubusercontent.com/allvegetable/openclaw-installer/main/install.ps1 | iex
```

或者下载后右键"以管理员身份运行"。

---

## install.sh（Linux/macOS）详细规格

### 整体流程

```
1. 环境检测（OS、架构、已有工具）
2. 安装 Git（如果没有）
3. 安装 nvm（如果没有）
4. 通过 nvm 安装 Node.js LTS（如果没有或版本太低）
5. npm install -g openclaw
6. 验证安装
7. 提示运行 openclaw onboard
```

### 1. 环境检测

检测并打印：
- OS 类型：macOS / Ubuntu / Debian / Fedora / CentOS / Arch / 其他 Linux
- 架构：x64 / arm64
- 已安装的工具：git、node、npm、nvm、openclaw
- 如果已安装 openclaw，显示当前版本，询问是否升级

输出风格：
```
🔍 检测系统环境...
   系统: Ubuntu 24.04 (x64)
   Git: ✅ 已安装 (2.43.0)
   Node.js: ❌ 未安装
   OpenClaw: ❌ 未安装
```

### 2. 安装 Git

- 先检测 `git --version`，有就跳过
- macOS：`xcode-select --install`（会弹系统对话框）
- Ubuntu/Debian：`sudo apt-get update && sudo apt-get install -y git`
- Fedora/CentOS：`sudo dnf install -y git` 或 `sudo yum install -y git`
- Arch：`sudo pacman -S --noconfirm git`

如果 sudo 失败：
```
❌ 安装 Git 需要管理员权限，但 sudo 失败了。
   请手动运行: sudo apt-get install git
   或者联系你的系统管理员。
```

### 3. 安装 nvm

- 先检测 `command -v nvm`，有就跳过
- 如果已有系统 Node.js >= 20 且 npm >= 10，也跳过 nvm，直接用系统的
- 安装命令：`curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.3/install.sh | bash`
- 安装后 source 对应的 shell rc 文件（~/.bashrc, ~/.zshrc）
- 验证：`nvm --version`

如果 curl 失败（网络问题）：
```
❌ 下载 nvm 失败，可能是网络问题。
   解决方案:
   1. 检查网络连接
   2. 如果在中国大陆，尝试设置代理:
      export https_proxy=http://你的代理地址:端口
      然后重新运行此脚本
   3. 手动安装 nvm: https://github.com/nvm-sh/nvm#installing-and-updating
```

### 4. 安装 Node.js

- `nvm install --lts`
- `nvm use --lts`
- `nvm alias default lts/*`
- 验证：`node --version`（需要 >= 20）、`npm --version`（需要 >= 10）

如果版本太低：
```
⚠️ Node.js 版本太低 (v16.x)，OpenClaw 需要 v20+
   正在安装最新 LTS 版本...
```

### 5. 安装 OpenClaw

- 检测中国大陆网络环境（通过 `curl -s --max-time 3 https://registry.npmjs.org` 测试连通性）
- 如果 npmjs.org 不通，自动设置淘宝镜像：`npm config set registry https://registry.npmmirror.com`
- `npm install -g openclaw`
- 如果安装失败，分析错误类型：
  - EACCES → "权限问题。如果你没用 nvm，请运行: sudo npm install -g openclaw"
  - ETIMEOUT/ECONNREFUSED → "网络超时。请检查网络或设置代理/镜像"
  - ERESOLVE → "依赖冲突。请运行: npm install -g openclaw --force"
  - 其他 → 显示错误信息 + "请截图发到 https://discord.com/invite/clawd 寻求帮助"

### 6. 验证安装

```
✅ OpenClaw 安装成功！
   版本: 2026.2.x
   位置: /home/user/.nvm/versions/node/v24.x.x/bin/openclaw

🚀 下一步: 运行以下命令开始配置
   openclaw onboard
```

### 错误处理原则

每个错误必须包含：
1. ❌ 明确说明什么失败了（用人话，不是 error code）
2. 📋 可能的原因（1-3 个最常见的）
3. 🔧 具体的解决命令（可以直接复制粘贴运行的）
4. 🆘 如果以上都不行，去哪里求助

### 脚本风格

- 用 emoji 标记状态（🔍 检测、✅ 成功、❌ 失败、⚠️ 警告、🚀 完成）
- 每一步开始前打印正在做什么
- 关键操作前打印将要执行的命令
- 不要静默失败，每个命令检查返回值
- 支持 `--cn` 参数强制使用中国镜像源
- 支持 `--dry-run` 参数只检测不安装
- 脚本顶部加 `set -euo pipefail`

### 语言

- 默认检测系统 locale，中文系统（zh_CN/zh_TW）显示中文提示
- 英文系统显示英文提示
- 所有提示文本用函数封装，方便切换语言

---

## install.ps1（Windows）详细规格

### 整体流程

```
1. 检查是否以管理员运行（不是则提示并退出）
2. 环境检测
3. 安装 Git for Windows（如果没有）
4. 安装 nvm-windows（如果没有）
5. 通过 nvm 安装 Node.js LTS
6. npm install -g openclaw
7. 验证安装
8. 提示运行 openclaw onboard
```

### 1. 管理员检查

```powershell
# 检查是否管理员
if (-NOT ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole] "Administrator")) {
    Write-Host "❌ 请以管理员身份运行此脚本" -ForegroundColor Red
    Write-Host "   右键 PowerShell → '以管理员身份运行' → 重新执行此脚本"
    exit 1
}
```

### 2. 环境检测

同 Linux 版，检测 git、node、npm、openclaw。

### 3. 安装 Git

- 检测 `git --version`
- 没有则下载 Git for Windows 安装包（从 https://github.com/git-for-windows/git/releases/latest）
- 静默安装：`/VERYSILENT /NORESTART /NOCANCEL /SP- /CLOSEAPPLICATIONS /RESTARTAPPLICATIONS /COMPONENTS="icons,ext\reg\shellhere,assoc,assoc_sh"`
- 安装后刷新 PATH

### 4. 安装 nvm-windows

- 检测 `nvm version`
- 没有则下载 nvm-windows（从 https://github.com/coreybutler/nvm-windows/releases/latest）
- 下载 nvm-setup.exe，静默安装
- 安装后刷新 PATH 环境变量

### 5. 安装 Node.js

- `nvm install lts`
- `nvm use lts`
- 验证版本

### 6. 安装 OpenClaw

同 Linux 版逻辑：
- 检测 npm registry 连通性
- 必要时设置淘宝镜像
- `npm install -g openclaw`
- 错误分析和人话提示

### 7. 验证和完成

同 Linux 版。

### Windows 特殊处理

- PowerShell 执行策略：脚本开头检查并临时设置 `Set-ExecutionPolicy Bypass -Scope Process`
- PATH 刷新：安装完 Git/nvm 后需要刷新当前 session 的 PATH
- 防火墙提示：如果下载被阻止，提示检查防火墙/杀毒软件
- WSL 检测：如果检测到 WSL 环境，提示用 install.sh 而不是 .ps1

### 错误处理

同 Linux 版原则，但错误信息适配 Windows 场景：
- "以管理员身份运行"而不是"sudo"
- "检查 Windows Defender / 防火墙"而不是"检查 iptables"
- 路径用反斜杠显示

---

## README.md

中英双语，包含：
- 一行安装命令（Linux/macOS 和 Windows）
- 手动安装步骤（给不信任 curl|bash 的用户）
- 常见问题 FAQ（网络问题、权限问题、版本问题）
- 卸载方法

---

## 测试

### test/test_linux.sh
- dry-run 模式测试所有检测逻辑
- 模拟各种错误场景（无网络、无权限、版本太低）
- 验证错误提示是否正确

### test/test_windows.ps1
- 同上，Windows 版

---

## 注意事项

- 脚本本身不需要任何依赖（纯 bash / 纯 PowerShell）
- 所有下载使用 HTTPS
- 不收集任何用户信息
- 幂等：重复运行不会破坏已有安装
- nvm 安装的 Node.js 不影响系统已有的 Node.js
