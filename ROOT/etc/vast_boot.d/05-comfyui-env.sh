#!/bin/bash
# Sourced early by Vast.ai boot_default.sh — do not set -e/-u/-o pipefail at top level.

export OPEN_BUTTON_PORT="${OPEN_BUTTON_PORT:-1111}"
export CADDY_HEADER_UP_LOCALHOST="${CADDY_HEADER_UP_LOCALHOST:-18188}"

if [ -z "${PORTAL_CONFIG:-}" ]; then
    export PORTAL_CONFIG="localhost:1111:11111:/:Instance Portal|localhost:8188:18188:/:ComfyUI|localhost:8080:18080:/:Jupyter|localhost:8384:18384:/:Syncthing"
elif [[ "${PORTAL_CONFIG}" != *"18188"* ]]; then
    export PORTAL_CONFIG="${PORTAL_CONFIG}|localhost:8188:18188:/:ComfyUI"
fi
