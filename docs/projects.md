# Projects (`projects/`)

`armada-tools` works on several other repositories without vendoring them and without
git submodules. `projects.json` is the manifest; `install.py` creates the `projects/`
layout and keeps clones up to date.

## Commands

```bash
./install.py                 # clone/refresh every project with auto != false
./install.py --list          # manifest + clone status (branch, commit, dirty)
./install.py --only armada,armor
./install.py --only mesa     # opt in to non-auto projects (mesa)
./install.py --all           # include every manifest entry
./install.py --update        # fetch + fast-forward clean checkouts
./install.py --ssh           # git@<host>: URLs instead of https
./install.py --dry-run       # print the plan, change nothing
./install.py --workspace     # write armada-tools.code-workspace (root + clones)
```

- Clones land in `projects/<name>` (override with `--projects-dir` or
  `PROJECTS_DIR`). Existing directories are never deleted or reset.
- `kind: fork` clones our fork as `origin` and adds `upstream`; `kind: upstream`
  clones upstream as `origin`. PR branches are pushed to `origin`; the upstream PR
  targets `upstream`.
- Optional fields: `branch` (checked out after clone), `from` (create the branch from
  another ref, e.g. `upstream/main`), `depth`, `auto: false` (skip unless requested).

## Current projects

### `armada` — Armada OS

Upstream `armada-os/armada`, fork `geeksville/armada`. Packages and image
configuration; device-local package builds use its own `packages/build-local.sh` in a
podman container on the device (see the `target-container-build` skill). Work
branches: `a8xx-hybrid-autotune` (Turnip autotune heuristic, PR #1150), backup of
overlay-bandwidth work.

### `armor` — Armor translator

Upstream `turnipos/armor`, fork `geeksville/armor`. x86-64/i386 → AArch64 translator
(Rust 1.99.1 via `rust-toolchain.toml`). Build from the devcontainer:

```bash
tools/build/armor-build.sh          # -> artifacts/armor-build/<sha>/ (armor-linux + 2 Wine DLLs)
```

Branches: `odin3` (translator work), `odin3-benchmarks` (benchmark suite +
results). Plan/results: `docs/plans/armor*.md`; procedure: `armor-translator` skill.

### `machlator` — macOS arm64 games on ARM64 Linux

Upstream `K1rAQu/Machlator`, fork `geeksville/Machlator`. The working base is the
`upstream-main` branch tracking `upstream/main`; refresh it before any build/test
(`git -C projects/machlator fetch upstream && git -C projects/machlator checkout
upstream-main && git -C projects/machlator merge --ff-only upstream/main`).

```bash
workstreams/machlator/tools/build-machlator.sh [--install]   # needs Docker/Podman (docs/devcontainer.md)
workstreams/machlator/tools/build-vela-fsr4.sh [--install]
```

Plans, recon and exported patches: `workstreams/machlator/`; skill:
`mac-on-arm-linux`. PR branches: `pr-factorio`, `pr-lens-l2`, `pr-valheim`,
`pr-8fps`, `pr-speedups`, and local archival branches.

### `vela` — NPU upscaling / FSR 4

Upstream `zrprod9-cmyk/vela`, fork `geeksville/vela`. PR branches `pr-enshrouded`,
`pr-vela-fgeable`, `pr-vela-vk-handback`, `pr-dxgi-spoof-arm64ec`. Notes:
`docs/plans/enshrouded-optim.md`, `docs/bug-reports/pr-vela-*.md`.

### `asterwake` — Switch 2 / Switch 1 games natively on ARM64 Linux

Upstream `Link-248/asterwake` (`kind: upstream`, branch `main`), the Banana Native line with
its own Linux host (`linux/`): the game's ARM64 code runs natively, graphics go to
Vulkan/Turnip, packs are prepared from your own `.nup` dump. Its lineage is nativizer →
Banana Native → Asterwake, and its `linux/` tree is close to `banananative`'s, with two
differences that matter here: **one host per game** (`linux/build/<title ID>/nxhost_<title ID>`,
the profile is compiled in) and no FFmpeg/AAC decoder. Build and run it bare (no AppImage):

```bash
workstreams/asterwake/tools/asterwake-bare.sh sync     # device tree ~/asterwake/src = main + clone diff
workstreams/asterwake/tools/asterwake-bare.sh build    # podman on odin3: SDL3, nxhost_<ID>, AppDir
workstreams/asterwake/tools/asterwake-bare.sh selftest # Vulkan self-test of the host (no game needed)
workstreams/asterwake/tools/asterwake-bare.sh prepare <game.nup>   # packer in the container
workstreams/asterwake/tools/asterwake-bare.sh run <pack folder>
```

`ASTERWAKE_IDS` picks the games built into the AppDir (default `0400C3F00006E000`, Mario
Kart World). Notes and device details: `workstreams/asterwake/README.md`.

### `banananative` — Switch games natively on ARM64 Linux

Upstream `Wick3dPhant0m/BananaNative` on the `android` branch (`kind: upstream`).
Its `linux/` tree is an experimental aarch64 host that plays Switch game packs
made from your own `.nup` dump (glibc, Vulkan/Turnip, SDL3). `banananative-appimage`
(`endSly/BananaNative-AppImage`) is the community AppImage build for the same host:
`build.sh` fetches the head of `android` into its own `build/src` (needs Docker,
`rsvg-convert` and, when upstream's translator is behind, a .NET 10 SDK) and applies
its `patches/`. The patches and the release steps `build.sh` does are reused for the
bare (non-AppImage) build on the device:

```bash
workstreams/banananative/tools/banana-bare.sh sync     # device tree ~/banana/src = clone @ HEAD + patches
workstreams/banananative/tools/banana-bare.sh build    # podman on odin3: SDL3, FFmpeg, nxhost (catalog)
workstreams/banananative/tools/banana-bare.sh selftest # Vulkan self-test of the host (no game needed)
workstreams/banananative/tools/banana-bare.sh run <pack folder>
```

Notes and the bare-run environment: `workstreams/banananative/README.md`.

### Reference clones

`gamescope`, `mangohud` and (opt-in, deeper) `mesa` are `kind: upstream` checkouts
for reading/experimenting; our Gamescope/MangoHud overlay work is documented in
`docs/plans/{gamescope-coalesce-mangoapp,h2-overlay-bandwidth-fixes,mangohud-overhead}.md`
and in the armada project.

## Adding a project

Add an entry to `projects.json` (name, `kind`, URLs, optional `branch`/`from`/
`depth`/`auto`, `notes`), then `./install.py --only <name>`. Tools should resolve a
project as `${PROJECTS_DIR:-<repo>/projects}/<name>`, not by a hard-coded path.
