# Development image for armada-tools.
#
# A small, shared ARM64/Armada toolbox image: shell/python tooling, the pinned
# `just` task runner, clang/LLVM (Armor's ARM64EC object + PE checks), and a
# rustup toolchain that matches Armor's rust-toolchain.toml (so its first build
# needs no extra download). No Steam, no Java, no X11/GL, no privileged mode.
#
# The tool list comes from docs/devcontainer.md ("verified toolchain"); bump
# versions there together with this file.

FROM mcr.microsoft.com/devcontainers/base:noble

ARG USERNAME=vscode
ARG RUST_VERSION=1.99.1
ARG JUST_VERSION=1.59.0

USER root

# --- Core tooling -------------------------------------------------------------
# curl/wget/gnupg  fetch toolchains and pinned tarballs
# build-essential/pkg-config, clang/llvm/lld  C/C++ + ARM64EC object + PE checks
# binutils/gdb-multiarch  ELF/AArch64 core inspection
# radare2  reverse-engineering skill (disassembly)
# rsync/openssh-client  device tooling over ssh (tools/device/target)
# jq, shellcheck, ripgrep, file  everyday script/JSON/ELF inspection
# python3 (+pip/venv)  stdlib tools + throw-away analysis scripts
RUN apt-get update && apt-get -y install --no-install-recommends \
        ca-certificates curl wget gnupg \
        build-essential pkg-config \
        clang llvm lld binutils gdb-multiarch radare2 \
        git sudo ripgrep file less jq unzip \
        rsync openssh-client shellcheck \
        python3 python3-pip python3-venv \
    && rm -rf /var/lib/apt/lists/*

# --- just (task runner) -------------------------------------------------------
# Ubuntu noble ships just 1.21, too old for the repo Justfile; install the
# pinned upstream musl release and verify it against the published checksums.
RUN set -eux; \
    tarball="just-${JUST_VERSION}-x86_64-unknown-linux-musl.tar.gz"; \
    base="https://github.com/casey/just/releases/download/${JUST_VERSION}"; \
    wget -q -O "/tmp/$tarball" "$base/$tarball"; \
    wget -q -O /tmp/SHA256SUMS "$base/SHA256SUMS"; \
    (cd /tmp && grep " $tarball\$" SHA256SUMS | sha256sum -c -); \
    tar -xzf "/tmp/$tarball" -C /usr/local/bin just; \
    chmod 0755 /usr/local/bin/just; \
    rm -f "/tmp/$tarball" /tmp/SHA256SUMS; \
    just --version

# --- Rust (Armor + generic cross builds) --------------------------------------
# Armor pins 1.99.1 with aarch64-unknown-linux-musl / aarch64-pc-windows-msvc /
# arm64ec-pc-windows-msvc targets; pre-install them so the first
# `tools/build/armor-build.sh` does not have to download a toolchain. rustup
# still auto-installs any other rust-toolchain.toml a project asks for.
ENV RUSTUP_HOME=/usr/local/rustup \
    CARGO_HOME=/usr/local/cargo \
    PATH=/usr/local/cargo/bin:${PATH}

RUN curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs \
        | sh -s -- -y --no-modify-path --profile default --default-toolchain "${RUST_VERSION}" \
    && rustup component add rustfmt clippy rust-analyzer \
    && rustup target add aarch64-unknown-linux-musl aarch64-pc-windows-msvc arm64ec-pc-windows-msvc \
    && chmod -R a+w "${RUSTUP_HOME}" "${CARGO_HOME}"

USER ${USERNAME}

RUN mkdir -p /home/${USERNAME}/.local/bin
ENV PATH="/home/${USERNAME}/.local/bin:${PATH}"

WORKDIR /workspaces/armada-tools
