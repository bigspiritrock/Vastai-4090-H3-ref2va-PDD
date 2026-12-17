#!/bin/bash
set -eo pipefail

utils=/opt/supervisor-scripts/utils
[ -f "${utils}/logging.sh" ] && . "${utils}/logging.sh"
[ -f "${utils}/environment.sh" ] && . "${utils}/environment.sh"

COMFYUI_DIR="${COMFYUI_DIR:-${WORKSPACE:-/workspace}/ComfyUI}"

# Wait briefly for Vast.ai first-boot workspace sync
for _ in $(seq 1 60); do
    [ -f "${COMFYUI_DIR}/main.py" ] && break
    sleep 2
done

. /venv/main/bin/activate
cd "${COMFYUI_DIR}"

COMFYUI_LISTEN="${COMFYUI_LISTEN:-127.0.0.1}"
COMFYUI_PORT="${COMFYUI_PORT:-18188}"

exec python main.py \
    --listen "${COMFYUI_LISTEN}" \
    --port "${COMFYUI_PORT}" \
    --enable-manager \
    ${COMFYUI_ARGS:-}
