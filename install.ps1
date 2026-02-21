param(
  [switch]$CN,
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$script:MinNodeMajor = 20
$script:MinNpmMajor = 10
$script:IsZh = $CN -or ((Get-UICulture).Name -like 'zh-*')
$script:SkipAdminCheck = ($env:OPENCLAW_SKIP_ADMIN_CHECK -eq '1')
$script:TestScenario = if ($env:OPENCLAW_TEST_SCENARIO) { $env:OPENCLAW_TEST_SCENARIO } else { '' }

function Get-Text {
  param([string]$Zh,[string]$En)
  if ($script:IsZh) { return $Zh }
  return $En
}

function Write-Step { param([string]$Message) Write-Host "[CHECK] $Message" }
function Write-Success { param([string]$Message) Write-Host "[OK] $Message" -ForegroundColor Green }
function Write-Warn { param([string]$Message) Write-Host "[WARN] $Message" -ForegroundColor Yellow }
function Write-Fail { param([string]$Message) Write-Host "[ERROR] $Message" -ForegroundColor Red }
function Write-Info { param([string]$Message) Write-Host "   $Message" }

function Test-Scenario {
  param([string]$Key)
  if ([string]::IsNullOrWhiteSpace($script:TestScenario)) { return $false }
  return (",$($script:TestScenario)," -like "*,$Key,*")
}

function Fail-WithHelp {
  param(
    [string]$Title,
    [string[]]$Reasons,
    [string[]]$Fixes,
    [string]$Escalation = 'https://discord.com/invite/clawd'
  )

  Write-Fail $Title
  Write-Info (Get-Text '[INFO] 可能原因:' '[INFO] Possible reasons:')
  foreach ($reason in $Reasons) { Write-Info "- $reason" }
  Write-Info (Get-Text '[FIX] 解决方案:' '[FIX] Fix:')
  foreach ($fix in $Fixes) { Write-Info "- $fix" }
  Write-Info (Get-Text '[HELP] 仍然失败?' '[HELP] Still blocked?')
  Write-Info $Escalation
  exit 1
}

function Invoke-StepCommand {
  param([string]$Command)
  Write-Info ((Get-Text '执行: ' 'Running: ') + $Command)
  if ($DryRun) { return }
  Invoke-Expression $Command
}

function Refresh-Path {
  $machinePath = [Environment]::GetEnvironmentVariable('Path', 'Machine')
  $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
  $env:Path = "$machinePath;$userPath"
}

function Is-Admin {
  $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
  $principal = New-Object Security.Principal.WindowsPrincipal($identity)
  return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Ensure-ExecutionPolicy {
  try {
    Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope Process -Force
  }
  catch {
    Write-Warn (Get-Text '无法设置执行策略 Bypass，将继续尝试执行。' 'Failed to set ExecutionPolicy Bypass; continuing anyway.')
  }
}

function Test-WSL {
  if ($env:WSL_DISTRO_NAME) { return $true }
  try {
    $uname = (uname -a 2>$null | Out-String)
    return ($uname -match 'Microsoft|WSL')
  }
  catch {
    return $false
  }
}

function Get-ToolVersion {
  param([string]$Cmd, [string]$Args = '--version')

  if (Test-Scenario "missing-$Cmd") { return $null }

  if (-not (Get-Command $Cmd -ErrorAction SilentlyContinue)) { return $null }
  if (Test-Scenario 'low-node' -and $Cmd -eq 'node') { return 'v16.20.2' }
  if (Test-Scenario 'low-node' -and $Cmd -eq 'npm') { return '8.19.4' }

  try {
    $raw = & $Cmd $Args 2>$null | Select-Object -First 1
    if (-not $raw) { return $null }
    $match = [regex]::Match($raw, '[vV]?\d+\.\d+\.\d+')
    if ($match.Success) { return $match.Value }
    return $raw
  }
  catch {
    return $null
  }
}

function Get-Major {
  param([string]$Version)
  if (-not $Version) { return 0 }
  $clean = $Version.TrimStart('v', 'V')
  return [int]($clean.Split('.')[0])
}

function Print-Environment {
  Write-Step (Get-Text '检测系统环境...' 'Checking system environment...')

  $os = [System.Environment]::OSVersion.VersionString
  $arch = if ([Environment]::Is64BitOperatingSystem) { 'x64' } else { 'x86' }
  Write-Info ((Get-Text '系统: ' 'System: ') + "$os ($arch)")

  $git = Get-ToolVersion -Cmd 'git'
  $node = Get-ToolVersion -Cmd 'node'
  $npm = Get-ToolVersion -Cmd 'npm'
  $nvm = Get-ToolVersion -Cmd 'nvm' -Args 'version'
  $openclaw = Get-ToolVersion -Cmd 'openclaw'

  Write-Info ("Git: " + ($(if ($git) { "[OK] " + (Get-Text '已安装' 'Installed') + " ($git)" } else { "[ERROR] " + (Get-Text '未安装' 'Not installed') })))
  Write-Info ("Node.js: " + ($(if ($node) { "[OK] " + (Get-Text '已安装' 'Installed') + " ($node)" } else { "[ERROR] " + (Get-Text '未安装' 'Not installed') })))
  Write-Info ("npm: " + ($(if ($npm) { "[OK] " + (Get-Text '已安装' 'Installed') + " ($npm)" } else { "[ERROR] " + (Get-Text '未安装' 'Not installed') })))
  Write-Info ("nvm: " + ($(if ($nvm) { "[OK] " + (Get-Text '已安装' 'Installed') + " ($nvm)" } else { "[ERROR] " + (Get-Text '未安装' 'Not installed') })))
  Write-Info ("OpenClaw: " + ($(if ($openclaw) { "[OK] " + (Get-Text '已安装' 'Installed') + " ($openclaw)" } else { "[ERROR] " + (Get-Text '未安装' 'Not installed') })))
}

function Confirm-Upgrade {
  if (-not (Get-Command openclaw -ErrorAction SilentlyContinue)) { return $true }
  if ($DryRun) { return $true }

  $reply = Read-Host (Get-Text 'OpenClaw 已安装，是否升级到最新版? [Y/n]' 'OpenClaw is installed. Upgrade to latest? [Y/n]')
  if ([string]::IsNullOrWhiteSpace($reply)) { return $true }
  return -not ($reply -match '^[Nn]')
}

function Resolve-LatestAsset {
  param(
    [string]$ApiUrl,
    [scriptblock]$Selector
  )
  if (Test-Scenario 'no-network') {
    throw (Get-Text '网络不可用，无法下载发布信息。' 'Network unavailable; cannot fetch release metadata.')
  }

  $release = Invoke-RestMethod -Uri $ApiUrl -Headers @{ 'User-Agent' = 'openclaw-installer' }
  $asset = $release.assets | Where-Object $Selector | Select-Object -First 1
  if (-not $asset) {
    throw (Get-Text '未找到匹配的安装包资源。' 'No matching installer asset found.')
  }
  return $asset.browser_download_url
}

function Download-File {
  param([string]$Url,[string]$Destination)
  Write-Info ((Get-Text '下载: ' 'Downloading: ') + $Url)
  if ($DryRun) { return }
  if (Test-Scenario 'download-fail') {
    throw (Get-Text '模拟下载失败。' 'Simulated download failure.')
  }
  Invoke-WebRequest -Uri $Url -OutFile $Destination -UseBasicParsing
}

function Install-GitIfNeeded {
  if ((Get-Command git -ErrorAction SilentlyContinue) -and -not (Test-Scenario 'missing-git')) {
    Write-Success (Get-Text 'Git 已安装，跳过。' 'Git already installed, skipping.')
    return
  }

  Write-Step (Get-Text '安装 Git for Windows...' 'Installing Git for Windows...')
  try {
    $url = Resolve-LatestAsset -ApiUrl 'https://api.github.com/repos/git-for-windows/git/releases/latest' -Selector { $_.name -match '64-bit\.exe$' -and $_.name -notmatch 'Portable' -and $_.name -notmatch 'thumbdrive' }
    $installer = Join-Path $env:TEMP 'git-installer.exe'
    Download-File -Url $url -Destination $installer

    Invoke-StepCommand "`"$installer`" /VERYSILENT /NORESTART /NOCANCEL /SP- /CLOSEAPPLICATIONS /RESTARTAPPLICATIONS /COMPONENTS=`"icons,ext\reg\shellhere,assoc,assoc_sh`""
    Refresh-Path
  }
  catch {
    Fail-WithHelp -Title (Get-Text '安装 Git 失败。' 'Git installation failed.') -Reasons @(
      (Get-Text '网络无法访问 GitHub 下载页' 'Network cannot reach GitHub releases'),
      (Get-Text 'Windows Defender 或防火墙阻止安装包执行' 'Windows Defender or firewall blocked installer execution')
    ) -Fixes @(
      (Get-Text '检查网络，并在浏览器中访问 GitHub Releases' 'Check network and open GitHub Releases in browser'),
      (Get-Text '临时放行安装程序后重试' 'Temporarily allow installer and retry')
    )
  }

  if ((Get-Command git -ErrorAction SilentlyContinue) -or $DryRun) {
    Write-Success (Get-Text 'Git 安装完成。' 'Git installation completed.')
  }
  else {
    Fail-WithHelp -Title (Get-Text 'Git 安装后仍不可用。' 'Git still unavailable after install.') -Reasons @(
      (Get-Text 'PATH 未刷新到当前 PowerShell 会话' 'PATH was not refreshed in current PowerShell session')
    ) -Fixes @(
      (Get-Text '关闭并重新打开 PowerShell，再运行 git --version' 'Restart PowerShell and run git --version')
    )
  }
}

function Install-NvmIfNeeded {
  if ((Get-Command nvm -ErrorAction SilentlyContinue) -and -not (Test-Scenario 'missing-nvm')) {
    Write-Success (Get-Text 'nvm-windows 已安装，跳过。' 'nvm-windows already installed, skipping.')
    return
  }

  $node = Get-ToolVersion -Cmd 'node'
  $npm = Get-ToolVersion -Cmd 'npm'
  if ((Get-Major $node) -ge $script:MinNodeMajor -and (Get-Major $npm) -ge $script:MinNpmMajor) {
    Write-Success (Get-Text '系统 Node.js/npm 版本满足要求，跳过 nvm。' 'System Node.js/npm meet requirements, skipping nvm.')
    return
  }

  Write-Step (Get-Text '安装 nvm-windows...' 'Installing nvm-windows...')
  try {
    $url = Resolve-LatestAsset -ApiUrl 'https://api.github.com/repos/coreybutler/nvm-windows/releases/latest' -Selector { $_.name -eq 'nvm-setup.exe' }
    $installer = Join-Path $env:TEMP 'nvm-setup.exe'
    Download-File -Url $url -Destination $installer

    Invoke-StepCommand "`"$installer`" /SILENT /NORESTART"
    Refresh-Path
  }
  catch {
    Fail-WithHelp -Title (Get-Text '安装 nvm-windows 失败。' 'nvm-windows installation failed.') -Reasons @(
      (Get-Text '下载被网络策略阻断' 'Download blocked by network policy'),
      (Get-Text '安装包被杀毒软件隔离' 'Installer quarantined by antivirus')
    ) -Fixes @(
      (Get-Text '检查 Windows Defender / 防火墙策略后重试' 'Check Windows Defender/firewall policy and retry'),
      (Get-Text '手动安装: https://github.com/coreybutler/nvm-windows/releases/latest' 'Manual install: https://github.com/coreybutler/nvm-windows/releases/latest')
    )
  }

  if ((Get-Command nvm -ErrorAction SilentlyContinue) -or $DryRun) {
    Write-Success (Get-Text 'nvm-windows 安装完成。' 'nvm-windows installation completed.')
  }
  else {
    Fail-WithHelp -Title (Get-Text 'nvm-windows 安装后仍不可用。' 'nvm-windows still unavailable after install.') -Reasons @(
      (Get-Text 'PATH 未刷新或安装失败' 'PATH not refreshed or install failed')
    ) -Fixes @(
      (Get-Text '重启 PowerShell 再执行 nvm version' 'Restart PowerShell and run nvm version')
    )
  }
}

function Ensure-Node {
  Write-Step (Get-Text '安装/切换 Node.js LTS...' 'Installing/switching Node.js LTS...')

  $node = Get-ToolVersion -Cmd 'node'
  if ((Get-Major $node) -gt 0 -and (Get-Major $node) -lt $script:MinNodeMajor) {
    Write-Warn (Get-Text "Node.js 版本太低 ($node)，OpenClaw 需要 v20+。正在安装最新 LTS..." "Node.js version too low ($node); OpenClaw requires v20+. Installing latest LTS...")
  }

  if ($DryRun) {
    Write-Info (Get-Text '执行: nvm install lts' 'Running: nvm install lts')
    Write-Info (Get-Text '执行: nvm use lts' 'Running: nvm use lts')
    Write-Success (Get-Text 'Dry-run: Node.js 安装步骤检查通过。' 'Dry-run: Node.js installation step validated.')
    return
  }

  if (-not (Get-Command nvm -ErrorAction SilentlyContinue) -and ((Get-Major $node) -lt $script:MinNodeMajor)) {
    Fail-WithHelp -Title (Get-Text '缺少 nvm，无法安装 Node.js LTS。' 'nvm missing; cannot install Node.js LTS.') -Reasons @(
      (Get-Text 'nvm-windows 安装未完成' 'nvm-windows installation incomplete')
    ) -Fixes @(
      (Get-Text '重新运行安装脚本，或手动安装 nvm-windows' 'Rerun installer or install nvm-windows manually')
    )
  }

  if (Get-Command nvm -ErrorAction SilentlyContinue) {
    & nvm install lts | Out-Null
    & nvm use lts | Out-Null
    Refresh-Path
  }

  $nodeNow = Get-ToolVersion -Cmd 'node'
  $npmNow = Get-ToolVersion -Cmd 'npm'
  if ((Get-Major $nodeNow) -lt $script:MinNodeMajor -or (Get-Major $npmNow) -lt $script:MinNpmMajor) {
    Fail-WithHelp -Title (Get-Text 'Node.js/npm 版本仍不满足要求。' 'Node.js/npm versions are still too low.') -Reasons @(
      (Get-Text 'nvm 切换未生效' 'nvm switch did not take effect'),
      (Get-Text '系统 PATH 仍优先旧版 Node.js' 'System PATH still points to old Node.js')
    ) -Fixes @(
      (Get-Text '执行: nvm list + nvm use lts' 'Run: nvm list + nvm use lts'),
      (Get-Text '重启 PowerShell 后重试' 'Restart PowerShell and retry')
    )
  }

  Write-Success (Get-Text "Node.js 环境已就绪 ($nodeNow, npm $npmNow)。" "Node.js environment is ready ($nodeNow, npm $npmNow).")
}

function Test-NpmRegistry {
  if ($CN) { return $false }
  if (Test-Scenario 'no-network') { return $false }
  try {
    Invoke-WebRequest -Uri 'https://registry.npmjs.org' -Method Head -TimeoutSec 3 -UseBasicParsing | Out-Null
    return $true
  }
  catch {
    return $false
  }
}

function Analyze-NpmError {
  param([string]$Text)
  if ($Text -match 'EACCES') { return 'EACCES' }
  if ($Text -match 'ETIMEOUT|ECONNREFUSED|ENOTFOUND') { return 'NETWORK' }
  if ($Text -match 'ERESOLVE') { return 'ERESOLVE' }
  return 'OTHER'
}

function Install-OpenClaw {
  param([bool]$ShouldUpgrade)

  if (-not $ShouldUpgrade) {
    Write-Warn (Get-Text '你选择了跳过升级，保持当前版本。' 'Upgrade skipped; keeping current version.')
    return
  }

  Write-Step (Get-Text '安装 OpenClaw...' 'Installing OpenClaw...')

  if (-not (Test-NpmRegistry)) {
    Write-Warn (Get-Text 'npm 官方源不可用，自动切换中国镜像。' 'npm official registry unreachable, switching to CN mirror.')
    Invoke-StepCommand 'npm config set registry https://registry.npmmirror.com'
  }

  Write-Info (Get-Text '执行: npm install -g openclaw' 'Running: npm install -g openclaw')
  if ($DryRun) {
    Write-Success (Get-Text 'Dry-run: OpenClaw 安装步骤检查通过。' 'Dry-run: OpenClaw installation step validated.')
    return
  }

  $output = ''
  $exitCode = 0
  try {
    if (Test-Scenario 'npm-eacces') { throw 'npm ERR! code EACCES' }
    if (Test-Scenario 'npm-timeout') { throw 'npm ERR! code ETIMEOUT' }
    if (Test-Scenario 'npm-eresolve') { throw 'npm ERR! code ERESOLVE' }

    $output = (& npm install -g openclaw 2>&1 | Out-String)
    $exitCode = $LASTEXITCODE
  }
  catch {
    $output = ($_ | Out-String)
    $exitCode = 1
  }

  if ($exitCode -ne 0) {
    $kind = Analyze-NpmError -Text $output
    switch ($kind) {
      'EACCES' {
        Fail-WithHelp -Title (Get-Text '安装 OpenClaw 失败：权限不足。' 'OpenClaw install failed: permission denied.') -Reasons @(
          (Get-Text 'npm 全局目录需要管理员权限' 'Global npm directory requires admin rights')
        ) -Fixes @(
          (Get-Text '在管理员 PowerShell 运行: npm install -g openclaw' 'Run in elevated PowerShell: npm install -g openclaw')
        )
      }
      'NETWORK' {
        Fail-WithHelp -Title (Get-Text '安装 OpenClaw 失败：网络超时/连接失败。' 'OpenClaw install failed: network timeout/connection error.') -Reasons @(
          (Get-Text '网络连接不稳定' 'Unstable network connection'),
          (Get-Text '防火墙阻止 npm 下载' 'Firewall blocked npm download')
        ) -Fixes @(
          (Get-Text '设置镜像: npm config set registry https://registry.npmmirror.com' 'Set mirror: npm config set registry https://registry.npmmirror.com'),
          (Get-Text '检查 Windows Defender / 防火墙策略' 'Check Windows Defender/firewall policy')
        )
      }
      'ERESOLVE' {
        Fail-WithHelp -Title (Get-Text '安装 OpenClaw 失败：依赖冲突。' 'OpenClaw install failed: dependency conflict.') -Reasons @(
          (Get-Text 'npm 依赖树解析冲突' 'npm dependency tree conflict')
        ) -Fixes @(
          (Get-Text '运行: npm install -g openclaw --force' 'Run: npm install -g openclaw --force')
        )
      }
      default {
        Fail-WithHelp -Title (Get-Text '安装 OpenClaw 失败：未知错误。' 'OpenClaw install failed: unknown error.') -Reasons @(
          (Get-Text 'npm 返回了未识别错误' 'npm returned an unrecognized error')
        ) -Fixes @(
          (Get-Text '复制报错后重试: npm install -g openclaw' 'Copy error details and retry: npm install -g openclaw')
        )
      }
    }
  }

  Write-Success (Get-Text 'OpenClaw 安装完成。' 'OpenClaw installation completed.')
}

function Verify-Install {
  Write-Step (Get-Text '验证安装结果...' 'Verifying installation...')
  if ($DryRun) {
    Write-Success (Get-Text 'Dry-run: 验证步骤通过。' 'Dry-run: verification step passed.')
    return
  }

  $cmd = Get-Command openclaw -ErrorAction SilentlyContinue
  if (-not $cmd) {
    Fail-WithHelp -Title (Get-Text '安装后找不到 openclaw 命令。' 'openclaw command not found after installation.') -Reasons @(
      (Get-Text 'PATH 未刷新' 'PATH not refreshed'),
      (Get-Text 'npm 全局目录未加入 PATH' 'npm global bin path missing from PATH')
    ) -Fixes @(
      (Get-Text '重启 PowerShell 后再运行 openclaw --version' 'Restart PowerShell and run openclaw --version')
    )
  }

  $version = (& openclaw --version 2>$null | Select-Object -First 1)
  Write-Success (Get-Text 'OpenClaw 安装成功！' 'OpenClaw installed successfully!')
  Write-Info ((Get-Text '版本: ' 'Version: ') + $(if ($version) { $version } else { 'unknown' }))
  Write-Info ((Get-Text '位置: ' 'Path: ') + $cmd.Source)
  Write-Host ''
  Write-Host ('[NEXT] ' + (Get-Text '下一步: 运行以下命令开始配置' 'Next step: run this command to start onboarding'))
  Write-Info 'openclaw onboard'
}

function Main {
  Ensure-ExecutionPolicy

  if (Test-WSL) {
    Fail-WithHelp -Title (Get-Text '检测到 WSL 环境，请使用 install.sh。' 'WSL detected. Please use install.sh instead.') -Reasons @(
      (Get-Text 'WSL 里应该使用 Linux 安装流程' 'WSL should use the Linux installation flow')
    ) -Fixes @(
      (Get-Text '在 WSL 终端运行: bash install.sh' 'Run in WSL terminal: bash install.sh')
    )
  }

  if (-not $script:SkipAdminCheck -and -not (Is-Admin)) {
    Write-Fail (Get-Text '请以管理员身份运行此脚本。' 'Please run this script as Administrator.')
    Write-Host (Get-Text "   右键 PowerShell -> '以管理员身份运行' -> 重新执行此脚本" "   Right-click PowerShell -> 'Run as Administrator' -> rerun this script")
    exit 1
  }

  Print-Environment
  Install-GitIfNeeded
  Install-NvmIfNeeded
  Ensure-Node
  $shouldUpgrade = Confirm-Upgrade
  Install-OpenClaw -ShouldUpgrade $shouldUpgrade
  Verify-Install
}

Main
