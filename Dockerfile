FROM swift:6.0-noble

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    ca-certificates \
    curl \
    git \
    meson \
    ninja-build \
    libgtk-4-dev \
    libwayland-dev \
    wayland-protocols \
    libx11-dev \
    libxss-dev \
    pkg-config \
    && rm -rf /var/lib/apt/lists/*

# Build gtk4-layer-shell from source for Wayland overlay support
RUN git clone --depth 1 --branch v1.0.4 https://github.com/wmww/gtk4-layer-shell.git /tmp/gtk4-layer-shell \
    && meson setup /tmp/gtk4-layer-shell/build /tmp/gtk4-layer-shell \
        -Dprefix=/usr \
        -Dintrospection=false \
        -Dvapi=false \
        -Dtests=false \
        -Dexamples=false \
        -Ddocs=false \
    && ninja -C /tmp/gtk4-layer-shell/build install \
    && ldconfig \
    && rm -rf /tmp/gtk4-layer-shell

# Install Rust toolchain for lookcraft_core
RUN curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal
ENV PATH="/root/.cargo/bin:${PATH}"

WORKDIR /workspace
COPY app/core /workspace/app/core
COPY app/linux-swift /workspace/app/linux-swift
COPY scripts/build_linux.sh /workspace/scripts/build_linux.sh

RUN chmod +x /workspace/scripts/build_linux.sh && /workspace/scripts/build_linux.sh
RUN /workspace/dist/linux/lookcraft --smoke-test
