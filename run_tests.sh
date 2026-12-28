#!/bin/bash
# Runs every test: each block's tests, then the whole-chip tests in test/.
# Usage (from the repo root):  ./run_tests.sh
for d in blocks/*/; do
  if [ -f "$d/Makefile" ]; then
    echo "== $d"
    (cd "$d" && make 2>&1 | grep -E "TESTS=")
  fi
done
echo "== test/ (whole chip, through the real pins)"
(cd test && make 2>&1 | grep -E "TESTS=")