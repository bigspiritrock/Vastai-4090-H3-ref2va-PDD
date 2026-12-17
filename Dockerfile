# syntax=docker/dockerfile:1
FROM vastai/pytorch:2.10.0-cuda-13.0.3-24.04-2026-11-20

LABEL org.opencontainers.image.source="https://github.com/vastai/"
LABEL org.opencontainers.image.description="ComfyUI v0.46.0 with MiniMax H3 (INT8 pruned Ref2VA + 8-step PDD + FP16 Video VAE), SageAttention 2.2.0, and Triton for RTX 4090/5090 on Vast.ai"
LABEL maintainer="comfyui-minimax-h3"

ARG COMFYUI_VERSION="v0.46.0"
ARG SAGE_WHEEL_URL="https://github.com/kodxana/runpod-sageattention/releases/download/0.1.1/sageattention-2.2.0+torch2.10.0.cu130.sm90fix1-cp312-cp312-linux_x86_64.whl"
ARG H3_GRID_URL="https://raw.githubusercontent.com/Larryvrh/ComfyUI-MiniMax-H3-Turbo/a7624b4c00626a8ae7e78860769389d706565190/h3_silu_temb_grid.safetensors"
ARG H3_GRID_FALLBACK_URL="https://huggingface.co/deAPI-ai/minimax-h3-33b-int8/resolve/main/loras/h3_silu_temb_grid.safetensors"
ARG H3_GRID_SHA256="30eb3c2cc7fb6b470d9717ff840d359313ac27cd64b705e32da1baa10f72d6a8"

ENV DEBIAN_FRONTEND=noninteractive \
    PYTHONUNBUFFERED=1 \
    PIP_ROOT_USER_ACTION=ignore \
    COMFYUI_DIR="/workspace/ComfyUI" \
    PORTAL_CONFIG="localhost:1111:11111:/:Instance Portal|localhost:8188:18188:/:ComfyUI|localhost:8080:18080:/:Jupyter|localhost:8384:18384:/:Syncthing"

# Install system dependencies (ffmpeg for SaveVideo/CreateVideo muxing, aria2 for fast zero-cache downloads)
RUN set -euo pipefail && \
    apt-get update && \
    apt-get install -y --no-install-recommends \
        aria2 \
        ca-certificates \
        curl \
        ffmpeg \
        git \
        libgl1 \
        libglib2.0-0 \
        libsm6 \
        libxext6 \
        libxrender1 && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

# Install ComfyUI v0.46.0 + custom nodes + Triton + premade SageAttention wheel into /venv/main
RUN set -euo pipefail && \
    . /venv/main/bin/activate && \
    torch_version_pre="$(python -c 'import torch; print(torch.__version__)')" && \
    echo "Base PyTorch version: ${torch_version_pre}" && \
    python -c "import torch; assert torch.version.cuda is not None, 'Base PyTorch is not CUDA-enabled'" && \
    python - <<'PY' > /tmp/torch-constraints.txt
import importlib.metadata as m
for pkg in ("torch", "torchvision", "torchaudio", "triton", "pytorch-triton"):
    try:
        print(f"{pkg}=={m.version(pkg)}")
    except m.PackageNotFoundError:
        pass
PY
    mkdir -p /opt/workspace-internal && \
    git clone --depth 1 --branch "${COMFYUI_VERSION}" https://github.com/Comfy-Org/ComfyUI.git /opt/workspace-internal/ComfyUI && \
    cd /opt/workspace-internal/ComfyUI && \
    uv pip install --no-cache \
        --extra-index-url https://download.pytorch.org/whl/cu130 \
        --index-strategy unsafe-best-match \
        -c /tmp/torch-constraints.txt \
        -r requirements.txt && \
    if [ -f manager_requirements.txt ]; then \
        uv pip install --no-cache \
            --extra-index-url https://download.pytorch.org/whl/cu130 \
            --index-strategy unsafe-best-match \
            -c /tmp/torch-constraints.txt \
            -r manager_requirements.txt; \
    fi && \
    # Install required custom nodes
    cd /opt/workspace-internal/ComfyUI/custom_nodes && \
    git clone --depth 1 https://github.com/cicalooo/ComfyUI-H3-PowerLoraStack.git && \
    if [ -f ComfyUI-H3-PowerLoraStack/requirements.txt ]; then \
        uv pip install --no-cache -c /tmp/torch-constraints.txt -r ComfyUI-H3-PowerLoraStack/requirements.txt; \
    fi && \
    git clone --depth 1 https://github.com/kijai/ComfyUI-KJNodes.git && \
    uv pip install --no-cache -c /tmp/torch-constraints.txt -r ComfyUI-KJNodes/requirements.txt && \
    # Ensure Triton is present without altering PyTorch 2.10.0+cu130
    python -c "import triton; print('Existing Triton:', triton.__version__)" || \
        uv pip install --no-cache -c /tmp/torch-constraints.txt triton && \
    # Install premade SageAttention wheel (no-deps so torch 2.10.0+cu130 is untouched)
    SAGE_WHL="/tmp/$(basename "${SAGE_WHEEL_URL}")" && \
    curl -fSL "${SAGE_WHEEL_URL}" -o "${SAGE_WHL}" && \
    uv pip install --no-cache --no-deps "${SAGE_WHL}" && \
    rm -f "${SAGE_WHL}" /tmp/torch-constraints.txt && \
    # Verify PyTorch version unchanged and key packages installed
    torch_version_post="$(python -c 'import torch; print(torch.__version__)')" && \
    [ "${torch_version_pre}" = "${torch_version_post}" ] || { \
        echo "ERROR: PyTorch changed from ${torch_version_pre} to ${torch_version_post}"; exit 1; \
    } && \
    python -c "import torch, triton, comfy_kitchen, importlib.metadata as m; \
        print('torch:', torch.__version__, 'cuda:', torch.version.cuda, \
              'triton:', triton.__version__, \
              'comfy-kitchen:', m.version('comfy-kitchen'), \
              'sageattention:', m.version('sageattention'))"

# Bake small required assets (AdaLN grid for PDD LoRA on pruned H3 + workflow sample input PNGs)
RUN set -euo pipefail && \
    mkdir -p \
        /opt/workspace-internal/ComfyUI/models/diffusion_models \
        /opt/workspace-internal/ComfyUI/models/text_encoders \
        /opt/workspace-internal/ComfyUI/models/vae \
        /opt/workspace-internal/ComfyUI/models/loras \
        /opt/workspace-internal/ComfyUI/models/h3_adaln \
        /opt/workspace-internal/ComfyUI/input \
        /opt/workspace-internal/ComfyUI/user/default/workflows && \
    (curl -fSL "${H3_GRID_URL}" -o /opt/workspace-internal/ComfyUI/models/h3_adaln/h3_silu_temb_grid.safetensors || \
     curl -fSL "${H3_GRID_FALLBACK_URL}" -o /opt/workspace-internal/ComfyUI/models/h3_adaln/h3_silu_temb_grid.safetensors) && \
    echo "${H3_GRID_SHA256}  /opt/workspace-internal/ComfyUI/models/h3_adaln/h3_silu_temb_grid.safetensors" | sha256sum -c - && \
    curl -fSL "https://raw.githubusercontent.com/Comfy-Org/workflow_templates/refs/heads/main/input/red_superboy_on_city_roof.png" \
        -o /opt/workspace-internal/ComfyUI/input/red_superboy_on_city_roof.png && \
    curl -fSL "https://raw.githubusercontent.com/Comfy-Org/workflow_templates/refs/heads/main/input/mecha_dragon_lightning.png" \
        -o /opt/workspace-internal/ComfyUI/input/mecha_dragon_lightning.png

# Copy workflow, Vast.ai Supervisor/boot configs, Light Mode settings, and volume provisioning script
COPY workflows/PDD_video_minimax_h3_r2v.json /opt/workspace-internal/ComfyUI/user/default/workflows/PDD_video_minimax_h3_r2v.json
COPY ROOT /
COPY scripts/vastai_provision.sh /usr/local/bin/vastai_provision.sh

RUN set -euo pipefail && \
    chmod +x \
        /opt/supervisor-scripts/comfyui.sh \
        /etc/vast_boot.d/50-sync-h3-assets.sh \
        /usr/local/bin/vastai_provision.sh && \
    if command -v env-hash >/dev/null 2>&1; then env-hash > /.env_hash; fi

EXPOSE 8188 18188
