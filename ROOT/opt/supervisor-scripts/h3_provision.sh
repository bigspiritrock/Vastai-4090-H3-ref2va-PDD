#!/bin/bash
set -eo pipefail

utils=/opt/supervisor-scripts/utils
[ -f "${utils}/environment.sh" ] && . "${utils}/environment.sh"

if [ "${AUTO_DOWNLOAD_MODELS:-true}" != "true" ]; then
    echo "[h3-provision] AUTO_DOWNLOAD_MODELS=${AUTO_DOWNLOAD_MODELS}; skipping automatic download."
    exit 0
fi

COMFYUI_DIR="${COMFYUI_DIR:-${WORKSPACE:-/workspace}/ComfyUI}"
for _ in $(seq 1 60); do
    [ -f "${COMFYUI_DIR}/main.py" ] && break
    sleep 2
done

exec /usr/local/bin/vastai_provision.sh
