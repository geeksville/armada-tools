#!/usr/bin/env python3
"""Exercise armada's real Armada Store install path for `armor-proton`.

Uses the vendored engine from the armada checkout (branch armor-compat-tool):
catalog entry -> resolve_release -> install_component (download, checksum,
_extract_tar with filter="data", _compat_tool_payload, vdf rewrite, publish),
then checks the installed tree and remove_component. Sandboxed in a temp home.

Evidence it produced (2026-12-26, docs/plans/armor-compat-tool.md): the real
feed resolved to `armor-proton-prerelease`, `install_component` published a
tree whose compatibilitytool.vdf was rewritten to `armor-proton` / "Armor
Proton" / windows->linux, DLL sha256s matched armor-build-info.json, and
`remove_component` removed it. With EXPECT_CLEAN=1 it also asserts the FEX
runtime files are gone (false on the first prerelease, true after the rebuild).

Usage: armada-store-install-test.py <armada-checkout>   (EXPECT_CLEAN=1 optional)
"""
import hashlib
import json
import os
import pathlib
import sys
import tempfile
import threading

repo = pathlib.Path(sys.argv[1]).resolve()
store = repo / "decky/armada-store"
shared = repo / "decky/shared/armada-apps/py_modules"

work = pathlib.Path(tempfile.mkdtemp(prefix="store-install-"))
home = work / "home"
for path in (home / "Applications", work / "state", work / "bundled"):
    path.mkdir(parents=True)
os.environ.update({
    "DECKY_USER_HOME": str(home),
    "DECKY_USER": os.environ.get("USER", "vscode"),
    "DECKY_PLUGIN_DIR": str(store),
    "ARMADA_STORE_STATE_DIR": str(work / "state"),
    "ARMADA_BUNDLED_PLUGINS": str(work / "bundled"),
    "ARMADA_STORE_OS_VERSION_FILE": str(work / "version"),
})
sys.path[:0] = [str(store / "py_modules"), str(shared)]

import armada_store  # noqa: E402,F401  configures the profile
from armada_apps import catalog, installers  # noqa: E402

doc = json.loads((store / "catalog-v1.json").read_text())
entry = next(a for a in doc["apps"] if a["id"] == "armor-proton")
categories = {c["id"] for c in doc["categories"]}
problem = catalog.entry_problem(entry, categories)
assert problem is None, problem
print("catalog entry: ok", json.dumps(entry["install"], sort_keys=True))

install = entry["install"]
tag, url, stamp, checksum_url = installers.resolve_release(
    install["releases"], install["asset"], install.get("checksum"))
print("resolve_release:", tag, stamp, url.rsplit("/", 1)[-1], checksum_url.rsplit("/", 1)[-1])

cancel = threading.Event()
tag_out, stamp_out = installers.install_component(
    "armor-proton", install, cancel, lambda *a: None, lambda *a: None)
print("install_component:", tag_out, stamp_out)

dest = home / ".local/share/Steam/compatibilitytools.d/armor-proton"
assert dest.is_dir(), dest
vdf = (dest / "compatibilitytool.vdf").read_text()
print("vdf:", " ".join(line.strip() for line in vdf.splitlines() if line.strip().startswith('"')))
assert '"armor-proton"' in vdf and '"Armor Proton"' in vdf and '"windows"' in vdf
assert '"linux"' in vdf
assert (dest / "toolmanifest.vdf").is_file()
assert os.access(dest / "proton", os.X_OK)
version = (dest / "version").read_text().strip()
assert "armor-proton-0.1.0" in version, version
print("version:", version)
print("build info:", json.loads((dest / "armor-build-info.json").read_text())["dlls"])


def sha(rel):
    return hashlib.sha256((dest / rel).read_bytes()).hexdigest()


dll_a = sha("files/lib/wine/aarch64-windows/libarm64ecfex.dll")
dll_w = sha("files/lib/wine/aarch64-windows/libwow64fex.dll")
info = json.loads((dest / "armor-build-info.json").read_text())["dlls"]
assert dll_a == info["libarm64ecarmor.dll"]["sha256"], dll_a
assert dll_w == info["libwow64armor.dll"]["sha256"], dll_w
print("translator dlls match armor-build-info")
fex_left = [name for name in ("files/lib/wine/aarch64-unix/libarm64ecfex.so",
                              "files/lib/wine/aarch64-unix/libwow64fex.so",
                              "files/share/fex-emu") if (dest / name).exists()]
if os.environ.get("EXPECT_CLEAN") == "1":
    assert not fex_left, fex_left
    print("no FEX runtime files")
else:
    print("FEX runtime files present:", fex_left)

installers.remove_component("compattool", "armor-proton")
assert not dest.exists(), dest
print("remove_component: ok")
print("all ok")
