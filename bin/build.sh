#!/usr/bin/env bash
set -euo pipefail

if [ ! -d build ]; then
  meson setup build
fi

meson compile -C build
