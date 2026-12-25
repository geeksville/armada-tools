# Armor Proton — Armor as an Armada compatibility tool (like armada-proton)

**Date:** 2026-12-25
**Target:** odin3 (AYN Odin 3, Armada OS, Adreno 830 / Snapdragon 8 Elite, `SM8750`)
**Repos / branches:** `projects/armor/` (`geeksville/armor`) branch **`armor-proton`**
(off upstream `v0.3.1`, `d3cfd6a`); `projects/armada/` (`geeksville/armada`) branch
**`armor-compat-tool`** (off `upstream/main`, `06a11dbe`), one catalog entry.
**Related:** `docs/plans/armor.md` (Stages 1–5; Stage 3 proved the Wine switch and the
Factorio numbers), `.clinerules/skills/armor-translator/SKILL.md`,
`projects/armada/packages/armada-proton/` (armada-proton, the base being reused),
`projects/armada/decky/armada-store/catalog-v1.json`.

---

## Goal

Offer **Armor Proton**: a Steam compatibility tool that is Armada Proton's Proton
Experimental (same pins, patches and game fixes) with **Armor's** Wine CPU DLLs
doing x86-64/i386 instruction translation instead of FEX. It installs through
Armada Store like armada-proton and is picked per game under *Properties →
Compatibility*.

Distribution follows the armada-proton pattern exactly: most of the work lives in
the **armor fork** (the tool build + release CI, binaries published on
`geeksville/armor` GitHub releases); the armada side is a **one-entry catalog PR**
referencing those releases.

## How the pieces fit (verified in the repos, 2026-12-25)

- **Compat tools in Armada are Store releases, not image packages.**
  `packages/armada-proton/RELEASE.env` says so; the Store entry is
  `decky/armada-store/catalog-v1.json` `id: armada-proton` (`type: compattool`,
  `from: windows`, release feed + asset/checksum regexes, `path`).
  `decky/shared/armada-apps/py_modules/armada_apps/installers.py`
  (`_compat_tool_payload`, `install_component`) requires in the tarball: the
  `path` folder, `compatibilitytool.vdf` with `from_oslist == from` and
  `to_oslist == linux`, a `toolmanifest.vdf` whose `commandline` executable is
  inside the archive; it then rewrites `compatibilitytool.vdf` under the app id and
  unpacks to `~/.local/share/Steam/compatibilitytools.d/<id>`. Updates compare
  release tags/stamps (`updates.py`). `armada-control` lists installed tools from
  Steam's CompatManager (`src/lib/compatTools.ts`) — no UI change needed.
- **armada-proton's build** (`projects/armada/packages/armada-proton/`): `BASE.env`
  (Proton tag/commit + SDK image digest + component overrides), `build.sh` (Proton
  checkout → submodules → `patches/<tree>/*.patch` → game-fixes compile → `make all`
  → version stamp → required-files checks), release workflow
  `.github/workflows/release-armada-proton.yml` (ubuntu-24.04-arm, podman+runc,
  ccache, 300 min, prerelease on main push, tagged release on dispatch).
- **Armor under Wine:** `libarm64ecarmor.dll` / `libwow64armor.dll` are drop-ins
  for `libarm64ecfex.dll` / `libwow64fex.dll`; standalone builds import only
  `ntdll.dll`/`wow64.dll` and contain no FEX names. Wine loads the DLL named by
  `HKLM\Software\Microsoft\Wow64\{amd64,x86}` (FEX names in every prefix) from the
  tool's `files/lib/wine/aarch64-windows/`.
- **Armada launcher:** `armada-game-launch` writes a per-game `FEX_APP_CONFIG` JSON
  (FEX-only; Armor ignores it). Armor does inherit a few `FEX_*` env values by
  design (`docs/ENVIRONMENT.md` in armor), so some game-fix `fex` settings carry
  over; per-game Armada FEX profiles do not map to `ARMOR_*` yet (Phase 4).

## Design

**Translator wiring — Option R (implemented), prefix-stateless:**
ship Armor's standalone DLLs *under the names Wine asks for* in the tool's own
tree — `files/lib/wine/aarch64-windows/libarm64ecfex.dll` =
`libarm64ecarmor.dll`, `…/libwow64fex.dll` = `libwow64armor.dll`. Every prefix
(including ones created by armada-proton) keeps `Wow64\{amd64,x86}` at those
names, and each tool resolves them from its own `files/` tree:

- no prefix files or registry values are touched;
- a game can move Armada Proton ↔ Armor Proton in Steam in either direction;
- "verify integrity" is a no-op (`steamapps/common` untouched);
- engine identity is proven by `/proc/<pid>/maps` (path under
  `compatibilitytools.d/armor-proton/…`) and `ARMOR_STATS=1` / `ARMOR_SHIM_QUIET=0`.

Fallback **Option G** (only if Wine rejects a renamed drop-in DLL): keep Armor's
real names and add a `proton` script patch that copies them and sets the two
`Wow64` values each launch (the Stage 3 recipe). It needs prefix state and a
companion armada-proton patch so switching back resets the values — avoid.

**Source of the Proton portion (decided):** at build time `build.sh` fetches
`armada-os/armada` at `ARMADA_COMMIT` (pinned in `compat/armor-proton/BASE.env`),
sparse-fetches `packages/armada-proton`, verifies it is there, and uses its
`patches/`, `game-fixes/` and `BASE.env` component overrides (`COMPONENT_COMMITS`,
`REPLACED_COMPONENTS`, `SAREK_*`). Our `BASE.env` Proton pins must equal that
commit's `BASE.env` pins (checked), so a base bump on either side fails the build
instead of drifting. armada-proton stays the single source of truth for the
Proton/Wine/game-fix work.

**Deliverables**

```text
projects/armor/ (branch armor-proton)
├── compat/armor-proton/
│   ├── BASE.env              Proton pins + ARMADA_REPO/ARMADA_COMMIT
│   ├── RELEASE.env           VERSION=0.1.0  (tag armor-proton-v<VERSION>)
│   ├── build.sh              SDK-image build: armada patches/game-fixes + Armor DLLs
│   ├── README.md
│   └── tools/{prepare-dlls.sh,build-local.sh,check-release.py}
└── .github/workflows/release-armor-proton.yml
    ├── translators job  build both DLLs from the tree -> armor-dlls artifact
    └── tool job         Proton SDK build -> armor-proton.tar.gz(+.sha256)
                         -> check-release.py -> prerelease / tagged release

projects/armada/ (branch armor-compat-tool, PR to armada-os/armada)
└── decky/armada-store/catalog-v1.json   + one entry: id armor-proton
```

**Release layout** (`armor-proton.tar.gz`, folder `armor-proton`): Proton tree +
game fixes, `files/lib/wine/aarch64-windows/libarm64ecfex.dll` /
`libwow64fex.dll` (Armor's DLLs), `armor-build-info.json` (Armor commit/tag,
`ARMOR_BUILD_TAG`, DLL SHA-256s, source URL), `LICENSE.armor` (GPL-3.0-only +
source pointer), `compatibilitytool.vdf` display name "Armor Proton",
`version` = `<proton stamp> …-armor-proton-<VERSION>`.

**Catalog entry** (added to `catalog-v1.json`):

```json
{
  "id": "armor-proton",
  "name": "Armor Proton",
  "summary": "Proton Experimental with Armada's fixes and the Armor translator",
  "note": "Choose it under a game's Properties > Compatibility. Switching a game back to Armada Proton in the same prefix is safe.",
  "category": "compattools",
  "icon": "https://raw.githubusercontent.com/geeksville/armor/44e58b8757d93365eeb348b31df662bd07210e17/assets/armor-icon.svg",
  "devices": [["SM8750"]],
  "install": {
    "type": "compattool",
    "from": "windows",
    "releases": "https://api.github.com/repos/geeksville/armor/releases?per_page=20",
    "asset": "^armor-proton\\.tar\\.gz$",
    "checksum": "^armor-proton\\.tar\\.gz\\.sha256$",
    "path": "armor-proton",
    "version": "^armor-proton-v(.+)$"
  }
}
```

`releases?per_page=20` (not `/latest`): the fork's release page also carries
translator releases, and `resolve_release` picks the newest release *that has a
matching asset*. `devices` gates to Snapdragon 8 Elite for now (Armor needs
LSE2/LRCPC2/FlagM/AFP; widen after a hardware check). `icon` is a raw URL pinned
to a fork commit that has `assets/armor-icon.svg`.

## Phases

### Phase 0 — branches + scaffold (done 2026-12-25)
- `projects/armor`: local `main` fast-forwarded to `upstream/main` (`d3cfd6a`,
  v0.3.1); branch `armor-proton` created from it; `compat/armor-proton/**`,
  workflow and `.gitignore` entries added and committed locally (not pushed yet).
- `projects/armada`: branch `armor-compat-tool` from `upstream/main`
  (`06a11dbe`); catalog entry added; `tests/armada-store-test.sh` and
  `tools/check-store-catalog.py` must pass.
- Armor's `ARMADA_COMMIT` pin: `06a11dbedea8aca87e6c0dcffb47e7b006bdba91`.

### Phase 1 — first build + device smoke (next)
1. Push `armor-proton` to `geeksville/armor`; watch the `translators` job (verify
   clang on ubuntu-24.04-arm accepts `--target=arm64ec-pc-windows-msvc`; fallback:
   build DLLs in the devcontainer image or on `macos-15` like upstream's
   reproducible-artifacts job).
2. Watch the `tool` job (~4 h cold; ccache thereafter). Any failure in the shared
   Proton portion reproduces armada-proton's build — compare against
   `packages/armada-proton/build.sh` at the pinned commit.
3. Device smoke on odin3 with the prerelease tarball (or tagged release):
   - unpack manually to `~/.local/share/Steam/compatibilitytools.d/armor-proton`,
     restart Steam, pick a known-good title (Factorio win64 depot, checksum
     `3032546987` from `docs/reports/odin3-armor-factorio.md`, or a lighter title);
   - prove Armor: `/proc/<pid>/maps` shows the DLL under
     `compatibilitytools.d/armor-proton/…`; `ARMOR_STATS=1` prints
     `armor: stats …`; `ARMOR_SHIM_QUIET=0` banner in the log;
   - same prefix under *Armada Proton* afterwards loads FEX again (path under
     `…/armada-proton/…`), no prefix surgery;
   - if Option R fails here, switch to Option G and record why.
4. Bump `RELEASE.env` if the first cut needs changes, then `workflow_dispatch` to
   publish `armor-proton-v0.1.0`.

### Phase 2 — the armada PR
1. Run the armada checks (`tests/armada-store-test.sh`,
   `tools/check-store-catalog.py`, `just test` in armada-tools) and PII guard.
2. Push `armor-compat-tool` to `geeksville/armada`, draft PR to `armada-os/armada`
   (one file: the catalog entry). Merging publishes the catalog to R2
   (`publish-store-catalog.yml`).
3. Store install/update/uninstall on odin3; confirm the engine loaded from the
   Store-installed folder.

### Phase 3 — docs/record
- Update this doc with results/pins; pointer in `docs/plans/armor.md` Stage 5;
  note in `.clinerules/skills/armor-translator/SKILL.md`; `docs/benchmarks.md`
  only if a comparison is recorded.

### Phase 4 (optional later)
- Map armada's `fexProfile`/`fexConfig` onto `ARMOR_TSO`/`ARMOR_PROFILE` (proton
  patch reading `armada-game-launch`'s config, or an `armor` translator module in
  armada's launcher, cf. `docs/plans/armor.md` Stage 5.1).

## Risks / mitigations

| Risk | Mitigation |
| --- | --- |
| Wine rejects the renamed drop-in DLL (Option R) | First device test; fall back to Option G (registry switch, proven in Stage 3) |
| armada-proton patch/base moves | `ARMADA_COMMIT` + Proton-pin equality check fails loudly; bump both together |
| Proton SDK build ~4 h | ccache in the fork; path-triggered workflow; prerelease iteration; armada's 300-min timeout copied |
| clang/ARM64EC unavailable on ubuntu-24.04-arm | Verify in the translators job; fallbacks: devcontainer container image, or upstream's macos-15 recipe |
| GPL-3.0-only Armor binaries redistributed | `LICENSE.armor` + source URL/tag in tarball and notes; release notes list all source commits |
| Armor needs newer ARMv8.4/8.5 features | Catalog `devices: [["SM8750"]]` initially; check 8 Gen 2/3 before widening |
| Game fixes' `fex` settings inherited via `FEX_*` env | Documented; verify one fixed title under Armor; explicit mapping in Phase 4 |
| Store calls `/releases/latest` on the fork | Use `releases?per_page=20` so translator-only releases cannot shadow the tool release |

## Status

- [x] Phase 0: branches, scaffold, plan doc
- [ ] Phase 1: CI build, release, odin3 smoke
- [ ] Phase 2: catalog PR merged, Store install verified
- [ ] Phase 3: docs/record
