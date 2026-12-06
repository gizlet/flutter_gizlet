#!/usr/bin/env bash
set -euo pipefail
sudo apt-get update -q
sudo apt-get install -yq --no-install-recommends \
  build-essential ca-certificates cmake curl pkg-config libdrm-dev libgbm-dev \
  libsystemd-dev libinput-dev libxkbcommon-dev libudev-dev libegl-dev \
  libgles-dev libgstreamer1.0-dev libgstreamer-plugins-base1.0-dev \
  patchelf unzip xz-utils "$@"
