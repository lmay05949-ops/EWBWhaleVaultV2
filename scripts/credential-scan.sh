#!/usr/bin/env bash
set -u

target=${1:-.}
if [ ! -d "$target" ]; then
  printf 'scan error\n'
  exit 2
fi

if rg -q --no-messages --no-ignore --hidden \
  --glob '!.git/**' \
  --glob '!node_modules/**' \
  -- '-----BEGIN (RSA|EC|OPENSSH|PRIVATE) KEY|AKIA[0-9A-Z]{16}|gh[pousr]_[A-Za-z0-9]{30,}|sk-[A-Za-z0-9]{20,}|xox[baprs]-[A-Za-z0-9-]{10,}|AIza[0-9A-Za-z_-]{35}' \
  "$target"; then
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
