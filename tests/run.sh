#!/bin/sh
# K70U-SmartGov repo checks: version consistency + required files.
# Run from repo root: sh tests/run.sh
set -u
fail=0

# 1. Required module files exist
for f in module.prop customize.sh service.sh post-fs-data.sh uninstall.sh config.cfg; do
  if [ ! -f "$f" ]; then
    echo "MISSING: $f"
    fail=1
  fi
done

# 2. Version in module.prop matches README badge and config.cfg
ver=$(sed -n 's/^version=//p' module.prop | head -1)
echo "module.prop version: $ver"
if [ -n "$ver" ]; then
  grep -q "$ver" README.md || { echo "README.md does not mention $ver"; fail=1; }
  grep -q "$ver" config.cfg || { echo "config.cfg does not mention $ver"; fail=1; }
fi

# 3. No Windows line endings in shell scripts (breaks on-device sh)
for f in $(find . -name '*.sh' -not -path './.git/*'); do
  if grep -q "$(printf '\r')" "$f"; then
    echo "CRLF line endings: $f"
    fail=1
  fi
done

if [ "$fail" -eq 0 ]; then
  echo "ALL CHECKS PASSED"
else
  echo "CHECKS FAILED"
fi
exit $fail
