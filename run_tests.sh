#!/bin/bash
# Runs every block's tests, one after another, and prints one result line per block.
# Usage (from the repo root):  ./run_tests.sh
for d in blocks/*/; do
  if [ -f "$d/Makefile" ]; then
    echo "== $d"
    (cd "$d" && make 2>&1 | grep -E "TESTS=")
  fi
done