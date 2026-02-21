$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$Root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$ScriptPath = Join-Path $Root 'install.ps1'

$pass = 0
$fail = 0

function Run-Case {
  param(
    [string]$Name,
    [string]$Scenario,
    [string[]]$Arguments,
    [int]$ExpectedExit,
    [string]$ExpectedPattern
  )

  Write-Host "[TEST] $Name"

  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = 'powershell.exe'
  $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$ScriptPath`" $($Arguments -join ' ')"
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $psi.UseShellExecute = $false
  $psi.CreateNoWindow = $true
  $psi.Environment['OPENCLAW_SKIP_ADMIN_CHECK'] = '1'
  if ($Scenario) { $psi.Environment['OPENCLAW_TEST_SCENARIO'] = $Scenario }

  $proc = New-Object System.Diagnostics.Process
  $proc.StartInfo = $psi
  [void]$proc.Start()
  $stdout = $proc.StandardOutput.ReadToEnd()
  $stderr = $proc.StandardError.ReadToEnd()
  $proc.WaitForExit()
  $output = "$stdout`n$stderr"

  if ($proc.ExitCode -ne $ExpectedExit) {
    Write-Host "  FAIL: expected exit $ExpectedExit, got $($proc.ExitCode)" -ForegroundColor Red
    Write-Host $output
    $script:fail++
    return
  }

  if ($output -notmatch $ExpectedPattern) {
    Write-Host "  FAIL: expected pattern '$ExpectedPattern'" -ForegroundColor Red
    Write-Host $output
    $script:fail++
    return
  }

  Write-Host '  PASS' -ForegroundColor Green
  $script:pass++
}

Run-Case -Name 'dry-run baseline' -Scenario '' -Arguments @('-DryRun') -ExpectedExit 0 -ExpectedPattern 'Checking system environment|检测系统环境'
Run-Case -Name 'dry-run no network' -Scenario 'no-network' -Arguments @('-DryRun') -ExpectedExit 0 -ExpectedPattern 'switching to CN mirror|切换中国镜像'
Run-Case -Name 'dry-run low node version' -Scenario 'low-node,missing-nvm' -Arguments @('-DryRun') -ExpectedExit 0 -ExpectedPattern 'version too low|版本太低'
Run-Case -Name 'npm timeout error' -Scenario 'npm-timeout' -Arguments @() -ExpectedExit 1 -ExpectedPattern 'network timeout|网络超时|连接失败'

Write-Host ''
if ($fail -eq 0) {
  Write-Host "All tests passed ($pass cases)." -ForegroundColor Green
  exit 0
}

Write-Host "Tests finished: $pass passed, $fail failed." -ForegroundColor Red
exit 1
