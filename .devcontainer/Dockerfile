# Development image for armada-tools.
#
# A small, shared ARM64/Armada toolbox image: shell/python tooling, the pinned
# `just` task runner, the GitHub CLI (`gh`), clang/LLVM (Armor's ARM64EC object +
# PE checks), and a rustup toolchain that matches Armor's rust-toolchain.toml (so
# its first build needs no extra download). No Steam, no Java, no X11/GL, no
# privileged mode.
#
# Base: Ubuntu 26.04 LTS ("resolute") from the same devcontainers family we used
# before (was noble / 24.04). It keeps the non-root `vscode` user, sudo and the
# devcontainer feature support; multi-arch (amd64 + arm64).
#
# The tool list comes from docs/devcontainer.md ("verified toolchain"); bump
# versions there together with this file.

FROM mcr.microsoft.com/devcontainers/base:resolute

ARG USERNAME=vscode
ARG RUST_VERSION=1.99.1
ARG JUST_VERSION=1.59.0
ARG GH_VERSION=2.108.0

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
# The distro's just lags the repo Justfile (needs `set shell`, variadic defaults);
# install the pinned upstream musl release and verify it against the published
# checksums.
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

# --- GitHub CLI (gh) ----------------------------------------------------------
# Pinned official release (multi-arch), checksum-verified. Used by git's
# credential helper (post-create), device/PR workflows and `./install.py --ssh`.
RUN set -eux; \
    arch="$(dpkg --print-architecture)"; \
    case "$arch" in amd64 | arm64) ;; *) echo "unsupported gh arch: $arch" >&2; exit 1 ;; esac; \
    tarball="gh_${GH_VERSION}_linux_${arch}.tar.gz"; \
    base="https://github.com/cli/cli/releases/download/v${GH_VERSION}"; \
    wget -q -O "/tmp/$tarball" "$base/$tarball"; \
    wget -q -O /tmp/gh-checksums.txt "$base/gh_${GH_VERSION}_checksums.txt"; \
    (cd /tmp && grep " $tarball\$" gh-checksums.txt | sha256sum -c -); \
    tar -xzf "/tmp/$tarball" -C /tmp; \
    install -m 0755 "/tmp/gh_${GH_VERSION}_linux_${arch}/bin/gh" /usr/local/bin/gh; \
    rm -rf "/tmp/$tarball" /tmp/gh-checksums.txt "/tmp/gh_${GH_VERSION}_linux_${arch}"; \
    gh --version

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
