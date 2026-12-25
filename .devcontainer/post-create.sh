#!/usr/bin/env bash
# Runs once after the devcontainer is created (devcontainer.json postCreateCommand).
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO"

echo "== armada-tools devcontainer: post-create"

# --- Working directories -------------------------------------------------------
mkdir -p "$REPO/projects" "$REPO/artifacts"

# --- Git: use the GitHub CLI credential helper when gh is available ------------
if command -v gh >/dev/null 2>&1; then
    gh_bin="$(command -v gh)"
    for host in github.com gist.github.com; do
        git config --global --unset-all "credential.https://$host.helper" || true
        git config --global --add "credential.https://$host.helper" "!$gh_bin auth git-credential"
    done
    echo "note: gh credential helper configured ($gh_bin); run 'gh auth login' once if you have not."
fi
if ! git config --global user.name >/dev/null 2>&1 || ! git config --global user.email >/dev/null 2>&1; then
    echo "note: git user.name/user.email are not set; set them before committing:"
    echo "      git config --global user.name 'Your Name'"
    echo "      git config --global user.email 'you@example.com'"
fi

# --- Toolchain report ----------------------------------------------------------
echo "-- toolchain"
git --version
just --version
python3 --version
shellcheck --version | head -n2
clang --version | head -n1
rustc --version
cargo --version
echo "   rust targets: $(rustup target list --installed | tr '\n' ' ')"
echo "   ssh keys visible: $(ls "$HOME/.ssh"/id_* 2>/dev/null | wc -l)"

# --- Project clones (read-only status; clone with ./install.py) ----------------
echo "-- projects (run ./install.py to clone/update)"
./install.py --list || true

echo "== post-create done"
