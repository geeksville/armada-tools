# armada-tools devcontainer

Open the repo in VS Code and choose **Dev Containers: Reopen in Container**.

- `Dockerfile` — the shared toolchain (see `docs/devcontainer.md` for the list and
  the "not included on purpose" list).
- `devcontainer.json` — low-permission settings: only `--network=host` and a
  read-only `~/.ssh` mount beyond the workspace; no privileged mode, no X11/audio,
  no Docker socket (opt-in documented in `docs/devcontainer.md`).
- `post-create.sh` — creates `projects/` + `artifacts/`, configures the `gh`
  credential helper when `gh` is present, warns about git identity, prints the
  toolchain versions and `./install.py --list`.

After the first start:

```bash
./install.py          # clone the project repositories
just test             # static checks
just target check     # device facts (TARGET_HOST=odin3)
```

Rebuild the container after changing the Dockerfile (`Dev Containers: Rebuild
Container`) and run the checklist in `docs/devcontainer.md`.
