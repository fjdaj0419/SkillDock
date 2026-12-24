#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ! -d .deps/Yams-6.1.0 ]]; then
    mkdir -p .deps
    curl -fsSL --retry 3 --retry-all-errors --connect-timeout 10 \
        -o .deps/Yams.tar.gz 'https://codeload.github.com/jpsim/Yams/tar.gz/refs/tags/6.1.0'
    shasum -a 256 --check <<'CHECKSUM'
9561244f85187e19a497e475741fa6dba0d33fb04e43c3f517718551c40c9efb  .deps/Yams.tar.gz
CHECKSUM
    tar -xzf .deps/Yams.tar.gz -C .deps
fi
