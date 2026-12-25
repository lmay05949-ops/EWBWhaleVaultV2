#!/usr/bin/env bash
set -u

target=${1:-.}
if [ ! -d "$target" ]; then
  printf 'scan error\n'
  exit 2
fi

pattern='-----BEGIN (RSA|EC|OPENSSH|PRIVATE) KEY|AKIA[0-9A-Z]{16}|gh[pousr]_[A-Za-z0-9]{30,}|sk-[A-Za-z0-9]{20,}|xox[baprs]-[A-Za-z0-9-]{10,}|AIza[0-9A-Za-z_-]{35}'

scan() {
  if command -v rg >/dev/null 2>&1; then
    rg -q --no-messages --no-ignore --hidden \
      --glob '!.git/**' \
      --glob '!node_modules/**' \
      -- "$pattern" "$target"
  else
    grep -rEq --exclude-dir=.git --exclude-dir=node_modules -- "$pattern" "$target"
  fi
}

if scan; then
  printf 'FAIL\n'
  exit 1
else
  status=$?
  if [ "$status" -eq 1 ]; then
    printf 'PASS\n'
  else
    printf 'scan error\n'
    exit 2
  fi
fi
