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
  "note": "Experimental on Armada OS. Choose it under a game's Properties > Compatibility. Switching a game back to Armada Proton in the same prefix is safe.",
  "category": "compattools",
  "icon": "https://raw.githubusercontent.com/geeksville/armor/44e58b8757d93365eeb348b31df662bd07210e17/assets/armor-icon.svg",
  "devices": [["SM7750", "SM8550", "SM8650", "SM8750"]],
  "install": {
    "type": "compattool",
    "from": "windows",
    "releases": "https://api.github.com/repos/geeksville/armor/releases?per_page=100",
    "asset": "^armor-proton\\.tar\\.gz$",
    "checksum": "^armor-proton\\.tar\\.gz\\.sha256$",
    "path": "armor-proton",
    "version": "^armor-proton-v(.+)$"
  }
}
```

`releases?per_page=100` (the API maximum; not `/latest`, which returns one
release without matching assets): `resolve_release` picks the newest release
*that has a matching asset* from the page. The fork's release workflow publishes
only `armor-proton*` releases (translator binaries are workflow artifacts, not
releases), so the page is tool-only today; 100 entries is the most the installed
Store's single-request `resolve_release` can read. `devices` lists the ARMv9
supported SoCs (`SM7750`, `SM8550`, `SM8650`, `SM8750`). `icon` is a raw URL
pinned to a fork commit that has `assets/armor-icon.svg`.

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
| Armor needs newer ARMv8.4/8.5 features | Catalog `devices` lists the ARMv9 supported SoCs (`SM7750`, `SM8550`, `SM8650`, `SM8750`); SM8250 (ARMv8.2 A77/A55) is excluded — it lacks LSE2/LRCPC2/FlagM/FRINTTS, so Armor's `ProcessInit` fails there |
| Game fixes' `fex` settings inherited via `FEX_*` env | Documented; verify one fixed title under Armor; explicit mapping in Phase 4 |
| Shared release page on the fork | `releases?per_page=100` (API max) + the workflow publishes only `armor-proton*` releases (translators are CI artifacts); `resolve_release` in shipped Stores reads one page only |

### Local smoke results (2026-12-25, before the CI build)
A local tree-assembly smoke on `odin3` (the exact post-`make all` steps of
`build.sh`: the installed `armada-proton` 11.0-20261203-7 tree + the two Armor
DLLs built by `tools/prepare-dlls.sh` + `compatibilitytool.vdf`/`version`
rewritten) proved the runtime path without waiting for a full Proton build:

- **Finding (important):** a prefix's `drive_c/windows/system32/libarm64ecfex.dll`
  and `libwow64fex.dll` are *symlinks to the compatibility tool that created the
  prefix*. Proton's `update_builtin_libs` only refreshes Wine builtin DLLs when a
  different tool runs the prefix, so an existing Armada Proton prefix **kept
  loading FEX from armada-proton's tree** even with `armor-proton`'s tree (verified:
  `/proc/<pid>/maps` showed `…/armada-proton/…/libarm64ecfex.dll`, no Armor
  banner). A fresh prefix would have linked the Armor tree's own DLLs.
- **Fix:** `compat/armor-proton/patches/proton/0001-proton-Refresh-the-ARM64EC-translator-links-when-the-tool-changes.patch`
  adds `CompatData.refresh_translator_links()`, called from `init_session` (covers
  `run`, `waitforexitandrun` and `runinprefix`): it re-points those two links at
  the current tool's files (a real file — a user's drop-in — is left alone; new
  prefixes are unchanged). `build.sh` applies `compat/armor-proton/patches/` after
  armada-proton's patches and asserts the method is in the `proton` script.
- **CLI smoke (Factorio 2.1.28 win64, appid 427520, prefix on `sd512`):**
  `proton runinprefix factorio.exe --mod-directory <empty> --benchmark <save>
  --benchmark-ticks 100 --benchmark-runs 1`, `ARMOR_STATS=1 ARMOR_SHIM_QUIET=0`.
  - Armada Proton (control): FEX path, no Armor banner, 1268 ms, checksum
    `4238788763`.
  - Armor Proton (patched tree): `/proc/<pid>/maps` =
    `…/armor-proton/…/libarm64ecfex.dll` (Armor's DLL, sha256 `e029c277…`),
    `armorshim[32:36] armor: lse=1 … afp=1 barrier=membarrier selftest=ok` and
    `armor: running x64 code on Armor`, stats lines, 2179 ms (cold 100-tick probe;
    disk cache warm run 1548 ms), checksum `4238788763` — identical to FEX.
  - Switch back with a fresh wineserver: Armada Proton loads FEX again
    (`…/armada-proton/…/libarm64ecfex.dll`).
  - Unpatched Armor tree + FEX-pointing prefix link: loads FEX (the failure mode
    the patch fixes).
- **GUI smoke (Steam Game Mode, Factorio launched by the running Steam client):**
  Armada Proton tree temporarily carrying Armor's DLLs (so the existing per-game
  compat mapping for 427520 applied, no Steam restart);
  `/proc/<pid>/maps` = `…/armor-proton-smoke/armor-proton/…/libarm64ecfex.dll`.
  `factorio-current.log`: `Initialised Direct3D[0]: Adreno (TM) 830`,
  `GPU accelerated compression Supported: yes`, `Parallel sprite loader
  initialized (threads: 7, bitmaps: 8808)`, `Factorio initialised` at 130 s
  (cold Armor JIT + sprite loading much slower than the headless CLI run),
  `Real VRAM usage for the whole program: 4358.75 MB`.
- Device restored: armada-proton's original FEX DLLs back (`74ca2d01…`,
  `5708cceb…`), prefix symlinks point at armada-proton, game stopped, staged
  trees removed; smoke scripts/evidence in `~/armor-proton-smoke/` on `odin3`
  (`smoke.sh`, `gui.sh`, `stage.sh`, `patch-proton.py`, `*.maps`, `*.out`).
- **Second game (Subnautica 264710, Unity 2019.4, Windows depot on `sd512`,
  originally mapped to `proton_11-arm64`):** installed the staged tree as
  `compatibilitytools.d/armor-proton` (via `sudo install -d` — the parent dir is
  root-owned on odin3) and tried `SteamClient.Apps.SpecifyCompatTool(264710,
  "armor-proton", "")` through Steam's CEF debug port (127.0.0.1:8080,
  `cef_eval.py`). The mapping changed, but the running Steam did not know the
  newly-added tool folder (it scans `compatibilitytools.d` at startup) and
  launched `Subnautica.exe` with **no** compat tool. So the GUI test used the
  known `armada-proton` tool with Armor's DLLs temporarily swapped in and the
  Subnautica prefix's two translator links re-pointed by hand (what the proton
  patch does automatically). Result: `/proc/<pid>/maps` = the swapped
  `armada-proton/.../libarm64ecfex.dll`, Unity log
  `Direct3D 11.0 [level 11.1] … Renderer: Adreno (TM) 830, VRAM: 11205 MB`,
  DXVK `system32/d3d11.dll` + `dxgi.dll` and `libvulkan` mapped, `Player.log`
  settled at the main menu (~40 s), 60 threads, ~1.2 GB RSS.
  Note for Phase 2: a compat tool installed into `compatibilitytools.d/` while
  Steam is running is only picked up after a Steam (session) restart — the
  Store install path should restart Steam or rely on the user's next launch/UI.
- Device restored after both games: armada-proton's FEX DLLs back (`74ca2d01…`,
  `5708cceb…`), `compatibilitytools.d/armor-proton` removed, Subnautica mapping
  back to `proton_11-arm64` (its prefix's other builtin symlinks were refreshed
  to armada-proton's tree by the armada-proton launch and will be refreshed back
  by Proton 11 on its next launch; the two translator links point at
  armada-proton's FEX DLLs), Factorio mapping still `armada-proton`, no games
  running. `~/armor-proton-smoke/` (16 MB) keeps the smoke scripts and logs.
### CPU baseline check for the `devices` list (2026-12-26)
Armor's runtime requires `HostFeatures::meets_baseline()` — **LSE, LSE2, LRCPC2,
FlagM, FRINTTS** (`crates/armor-runtime/src/host.rs`; ID registers read in
`crates/armor-arm64ec/src/armor.rs`; standard build's `ProcessInit` returns
`STATUS_NOT_SUPPORTED` below baseline, the WoW64 DLL ends the process). Documented
tested hosts (`docs/runtime.md` §0): Snapdragon 8 Gen 2 (QCS8550, Retroid Pocket 6)
and Snapdragon 8 Elite (SM8750, odin3). Mapping to the armadaos.dev supported SoCs:

| SoC | Cores | Armor baseline | Note |
| --- | --- | --- | --- |
| SM8750 (8 Elite, Oryon) | ARMv9 | ✓ (+FlagM2, AFP) | tested on odin3 (`lse/lse2/lrcpc2/flagm/flagm2/frintts/afp = 1`) |
| SM8650 (8 Gen 3) | Cortex-X4/A720/A520, ARMv9.2 | probably ✓ | same core family as 8 Gen 2, untested |
| SM8550 (8 Gen 2) | Cortex-X3/A715/A510, ARMv9 | ✓ | Armor's own test device (Retroid Pocket 6); no AFP, handled |
| SM7750 (7 Gen 4 / 7+ Gen 3 class) | A7xx/A520, ARMv9.2 | probably ✓ | untested; least certain of the four |
| SM8250 (865/870) | Cortex-A77/A55, **ARMv8.2** | **✗** | no LSE2/LRCPC2/FlagM/FRINTTS → Armor refuses x64 code |

So SM8250 devices (Retroid Pocket 5/Mini/Flip 2, MANGMI AIR Y Pro/Pocket Max, AYN
Thor Lite, AYANEO Pocket MICRO 2) would show "Armor Proton" and games would fail
to start — **SM8250 is excluded from the catalog `devices` list**
(`["SM7750", "SM8550", "SM8650", "SM8750"]`).

### CI build (2026-12-26) and FEX packaging
- Pushed `geeksville/armor` `armor-proton` → run **51861632519** `success` in ~1h25m
  (fresh ccache). `translators` job built both DLLs on `ubuntu-24.04-arm` (`clang 18`
  accepted `--target=arm64ec-pc-windows-msvc`); `tool` job built the Proton SDK image,
  packaged, `check-release.py` passed, and published the mutable
  `armor-proton-prerelease` (assets `armor-proton.tar.gz` 640 MB + `.sha256`).
  CI-built DLLs: `libarm64ecarmor.dll` `83a56813…` (differs from the devcontainer
  build `e029c277…` — different clang; same `build_tag cd1c855450fa82bd`),
  `libwow64armor.dll` `6a1236e5…` (identical to local).
- Verified the release tarball (`sha256sum -c` OK, `check-release.py` OK) by installing
  it as `compatibilitytools.d/armor-proton` on odin3 and running the Factorio CLI
  benchmark: Armor banner/stats, `/proc/<pid>/maps` =
  `compatibilitytools.d/armor-proton/…/libarm64ecfex.dll`, **no** FEX `.so` mapped,
  `Performed 100 updates in 1473 ms`, checksum `4238788763`.
- **FEX in the release notes:** they list armada-proton's Proton build inputs, which
  include the FEX submodule and `patches/FEX/*` — the notes were confused with "FEX
  ships in the tool". Two fixes: `build.sh` now deletes the FEX runtime files Proton
  builds (`files/lib/wine/aarch64-unix/lib{arm64ec,wow64}fex.so`, `files/share/fex-emu/`;
  verified on device that removing them keeps Armor working) and rewrites the notes to
  say Armor is the translator and the FEX inputs are inert; `check-release.py` rejects
  a tarball carrying those FEX runtime files (the old tarball fails as expected).
  The FEX patches are still applied at build time (armada-proton's tested patch set).
- **Store install path exercised with the real engine** (`tools/scratch/armada-store-install-test.py`,
  sandboxed temp home, 2026-12-26): `catalog.entry_problem` OK for the catalog
  entry; `resolve_release` on the real `geeksville/armor` feed picked
  `armor-proton-prerelease` + `armor-proton.tar.gz` + `.sha256`;
  `install_component` downloaded, verified checksum, extracted with
  `filter="data"`, passed `_compat_tool_payload`, rewrote
  `compatibilitytool.vdf` to name `armor-proton` / display "Armor Proton" /
  windows→linux, and published to `~/.local/share/Steam/compatibilitytools.d/armor-proton`;
  installed translator DLL hashes matched `armor-build-info.json`;
  `remove_component` removed it. That run used the first prerelease asset
  (before the FEX cleanup), so the FEX runtime files were still present as
  expected — the `EXPECT_CLEAN=1` re-run is due after the rebuild publishes.
- Steam GUI: the tool dir installed from the CI tarball is at
  `~/.local/share/Steam/compatibilitytools.d/armor-proton` (FEX runtime files removed
  there by hand until the next prerelease rebuild); Steam only scans
  `compatibilitytools.d` at startup, so a restart shows "Armor Proton". The Store path
  still needs the `armor-compat-tool` PR merged.
- Not yet done: rebuild/release with the FEX cleanup, Store install path.

## Status

- [x] Phase 0: branches, scaffold, plan doc
- [x] Local smoke: CLI + GUI on odin3, translator-link patch found and encoded
- [ ] Phase 1: CI build, release, re-verify from the built tarball
- [ ] Phase 2: catalog PR merged, Store install verified
- [ ] Phase 3: docs/record
