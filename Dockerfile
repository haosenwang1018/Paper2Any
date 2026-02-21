# Pre-build: MetaX registry requires authentication before build/pull.
# docker login --username=<USERNAME> --password=<TOKEN> cr.metax-tech.com
FROM cr.metax-tech.com/public-ai-release/maca/vllm-metax:0.13.0-maca.ai3.3.0.303-torch2.8-py312-ubuntu22.04-amd64

WORKDIR /app

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PATH="/opt/conda/bin:${PATH}"

RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    curl \
    fontconfig \
    fonts-noto-cjk \
    fonts-wqy-zenhei \
    fonts-wqy-microhei \
    git \
    inkscape \
    libgl1 \
    libglib2.0-0 \
    libgomp1 \
    libsm6 \
    libsndfile1 \
    libxext6 \
    libxrender1 \
    libreoffice \
    poppler-utils \
    wget \
    && fc-cache -fv \
    && rm -rf /var/lib/apt/lists/* \
    && wget -q https://github.com/wkhtmltopdf/packaging/releases/download/0.12.6.1-3/wkhtmltox_0.12.6.1-3.jammy_amd64.deb \
    && apt-get update \
    && apt-get install -y --no-install-recommends ./wkhtmltox_0.12.6.1-3.jammy_amd64.deb \
    && rm wkhtmltox_0.12.6.1-3.jammy_amd64.deb \
    && rm -rf /var/lib/apt/lists/*

COPY requirements-base.txt requirements-paper.txt requirements-paper-backup.txt ./

# Filter out torch/torchvision/torchaudio to preserve MetaX custom builds,
# then install remaining dependencies using conda's pip.
RUN grep -v -E "^torch==|^torchvision==|^torchaudio==" requirements-base.txt > /tmp/req-base.txt && \
    grep -v -E "^torch==|^torchvision==|^torchaudio==" requirements-paper.txt | \
      sed 's|-r requirements-base.txt|-r /tmp/req-base.txt|' > /tmp/req-paper.txt && \
    grep -v -E "^torch==|^torchvision==|^torchaudio==" requirements-paper-backup.txt | \
      sed 's|-r requirements-base.txt|-r /tmp/req-base.txt|' > /tmp/req-paper-backup.txt && \
    pip install --upgrade pip && \
    (pip install -r /tmp/req-paper.txt || pip install -r /tmp/req-paper-backup.txt)

# Install SAM3 (Segment Anything Model 3) from source
COPY sam3_src /tmp/sam3
# Patch SAM3 for MetaX torchvision 0.15.1 compatibility, then install
# (non-editable so pkg_resources can resolve __file__ for BPE assets)
RUN sed -i 's/v2.ToDtype(torch.uint8, scale=True)/v2.ToDtype(torch.uint8)/' /tmp/sam3/sam3/model/sam3_image_processor.py && \
    sed -i 's/v2.ToDtype(torch.float32, scale=True)/v2.ToDtype(torch.float32), v2.Lambda(lambda x: x \/ 255.0)/' /tmp/sam3/sam3/model/sam3_image_processor.py && \
    sed -i 's/v2\.functional\.to_image/torchvision.transforms.functional.pil_to_tensor/g' /tmp/sam3/sam3/model/sam3_image_processor.py && \
    sed -i '/from torchvision.transforms import v2/i import torchvision' /tmp/sam3/sam3/model/sam3_image_processor.py && \
    pip install /tmp/sam3 && \
    pip install decord pycocotools

COPY . .

# Clear matplotlib font cache so it picks up newly installed CJK fonts
RUN rm -rf /root/.cache/matplotlib /tmp/matplotlib*

EXPOSE 8000

CMD ["uvicorn", "fastapi_app.main:app", "--host", "0.0.0.0", "--port", "8000"]
