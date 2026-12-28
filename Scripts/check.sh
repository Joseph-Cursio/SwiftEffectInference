#!/bin/bash
#
# The checks to pass before a push or a merge: a build from scratch and every test, specs included.
# No GitHub workflow repeats them.
#
# Usage: Scripts/check.sh

set -euo pipefail
cd "$(dirname "$0")/.."

swift --version

# From scratch, because a partial rebuild can run a stale test binary.
echo "==> Clean"
swift package clean

echo "==> Tests, with the scenarios in Specs/"
swift test

echo "All checks passed."
