#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/install.sh"

pass_count=0
fail_count=0

run_case() {
  local name="$1"
  local expected_exit="$2"
  local expected_pattern="$3"
  shift 3

  echo "[TEST] $name"
  set +e
  local output
  output="$($@ 2>&1)"
  local code=$?
  set -e

  if [[ "$code" -ne "$expected_exit" ]]; then
    echo "  FAIL: expected exit $expected_exit, got $code"
    echo "$output"
    fail_count=$((fail_count + 1))
    return
  fi

  if ! grep -qE "$expected_pattern" <<<"$output"; then
    echo "  FAIL: expected pattern '$expected_pattern'"
    echo "$output"
    fail_count=$((fail_count + 1))
    return
  fi

  echo "  PASS"
  pass_count=$((pass_count + 1))
}

if [[ ! -x "$SCRIPT" ]]; then
  chmod +x "$SCRIPT"
fi

# 1) Baseline dry-run detection
run_case \
  "dry-run baseline" \
  0 \
  "Checking system environment|检测系统环境" \
  env OPENCLAW_TEST_SCENARIO="" "$SCRIPT" --dry-run

# 2) Simulate network issue (should switch mirror)
run_case \
  "dry-run no network" \
  0 \
  "switching to CN mirror|切换到中国镜像源|自动切换到中国镜像源" \
  env OPENCLAW_TEST_SCENARIO="no-network" "$SCRIPT" --dry-run

# 3) Simulate low Node version warning
run_case \
  "dry-run low node version" \
  0 \
  "Node\.js version is too low|Node\.js 版本太低" \
  env OPENCLAW_TEST_SCENARIO="low-node,missing-nvm" "$SCRIPT" --dry-run

# 4) Simulate sudo permission failure for Git install
run_case \
  "permission failure while installing git" \
  1 \
  "requires admin privileges, but sudo failed|需要管理员权限，但 sudo 失败" \
  env OPENCLAW_TEST_SCENARIO="missing-git,sudo-fail,missing-node,missing-npm,missing-nvm" "$SCRIPT"

echo
if [[ "$fail_count" -eq 0 ]]; then
  echo "All tests passed ($pass_count cases)."
  exit 0
fi

echo "Tests finished: $pass_count passed, $fail_count failed."
exit 1
